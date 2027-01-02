#!/usr/bin/env python3
"""Verify market initialization and replay in a disposable PostgreSQL container."""
import json
import os
from pathlib import Path
import secrets
import subprocess
import tempfile
import time
from uuid import NAMESPACE_URL, uuid5

from docker_tests import disposable_postgres
from synthetic_accounts import provision_accounts
from demo_media import with_demo_media_assets

ROOT = Path(__file__).resolve().parents[2]
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, capture_output=True, text=True, **kwargs).stdout.strip()


def main():
    password = secrets.token_hex(24)
    with tempfile.TemporaryDirectory(prefix="bthwani-market-check-") as temporary:
        executor = str(Path(temporary) / "migrate")
        run("go", "build", "-mod=readonly", "-o", executor, ".", cwd=ROOT / "tools/locked-migrate")
        with disposable_postgres(IMAGE, password, "market-check") as name:
            deadline = time.monotonic() + 90
            while True:
                try:
                    run("docker", "exec", name, "pg_isready", "-h", "127.0.0.1", "-U", "postgres", "-d", "stores")
                    break
                except subprocess.CalledProcessError:
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Isolated PostgreSQL did not become ready") from None
                    time.sleep(1)
            port = run("docker", "port", name, "5432/tcp")
            if not port.startswith("127.0.0.1:") or not port.removeprefix("127.0.0.1:").isdigit():
                raise RuntimeError("Unexpected PostgreSQL binding")

            def sql(statement):
                try:
                    return run("docker", "exec", "-i", name, "psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1",
                               "-U", "postgres", "-d", "stores", input=statement)
                except subprocess.CalledProcessError as error:
                    raise RuntimeError(error.stderr) from None

            sql("CREATE ROLE scope_runtime LOGIN; CREATE ROLE identity_runtime LOGIN; "
                "REVOKE CONNECT ON DATABASE stores FROM PUBLIC; GRANT CONNECT ON DATABASE stores TO scope_runtime;")
            run(executor, str(ROOT / "backend/database/migrations"), "up",
                env={**os.environ, "BTHWANI_MIGRATION_DSN": f"postgres://postgres:{password}@{port}/stores?sslmode=disable"})
            subjects = provision_accounts(
                {"customer", "merchant", "captain", "operator"}, Path(temporary), "synthetic-test-password",
                lambda email, _password: uuid5(NAMESPACE_URL, email), sql)
            delivery = (ROOT / "infra/dev/demo/delivery.sql").read_text()
            for role, subject in subjects.items():
                delivery = delivery.replace("@" + role, str(subject))
            market = with_demo_media_assets((ROOT / "infra/dev/demo/market.sql").read_text(), ROOT)
            staff_policy = (ROOT / "infra/dev/demo/staff-policy.sql").read_text()
            sql(delivery)
            sql(staff_policy)
            sql(market)
            sql((ROOT / "backend/internal/modules/finance/testdata/store_pickup_cash_checkout_verify.sql").read_text())
            sql((ROOT / "backend/internal/modules/finance/testdata/store_pickup_choice_verify.sql").read_text())
            sql((ROOT / "backend/internal/modules/finance/testdata/store_pickup_cash_verify.sql").read_text())
            sql((ROOT / "backend/internal/modules/commerce/testdata/measured_public_discount_verify.sql").read_text())
            sql("BEGIN;" + (ROOT / "infra/dev/demo/store-pickup-choice.sql").read_text()
                + (ROOT / "infra/dev/demo/store-pickup-choice.sql").read_text()
                + "DO $$ BEGIN IF NOT EXISTS(SELECT FROM finance.agreement_activations WHERE version_id='00000000-0000-4000-8000-00000000d697') THEN RAISE EXCEPTION 'Pickup choice seed failed'; END IF; END; $$; ROLLBACK;")
            sql("BEGIN;" + (ROOT / "infra/dev/demo/checkout-payment-choice.sql").read_text()
                + (ROOT / "backend/internal/modules/commerce/testdata/explicit_payment_choice_verify.sql").read_text() + "ROLLBACK;")
            shopping_sites = (ROOT / "infra/dev/demo/shopping-sites.sql").read_text()
            sql(shopping_sites)
            if sql("""SELECT count(*)=4 FROM shopping.sites
              WHERE active AND domain IN ('shein.com','aliexpress.com','amazon.com','noon.com');""") != "t":
                raise AssertionError("Synthetic shopping sites missing")
            sql(shopping_sites)
            if sql("""SELECT count(*)=4 FROM shopping.site_revisions r
              JOIN shopping.sites s ON s.id=r.site_id
              WHERE s.domain IN ('shein.com','aliexpress.com','amazon.com','noon.com');""") != "t":
                raise AssertionError("Synthetic shopping site replay changed revisions")
            sql("BEGIN;" + """DO $$ DECLARE s shopping.sites; publisher uuid; result jsonb; BEGIN
              SELECT provider_subject INTO STRICT publisher FROM identity.identity_links WHERE person_id=5;
              SELECT * INTO STRICT s FROM shopping.sites WHERE domain='shein.com';
              result:=shopping.save_site(publisher,s.id,NULL,s.revision,s.name,'shein-demo.example',false);
              IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN
                RAISE EXCEPTION 'Synthetic site edit failed';
              END IF;
            END $$;""" + shopping_sites + """DO $$ BEGIN
              IF NOT EXISTS(SELECT FROM shopping.sites WHERE domain='shein-demo.example' AND NOT active)
                OR EXISTS(SELECT FROM shopping.sites WHERE domain='shein.com') THEN
                RAISE EXCEPTION 'Synthetic site replay overwrote Operator edits';
              END IF;
            END $$; ROLLBACK;""")
            if sql("""SELECT NOT EXISTS(SELECT FROM merchants.store_drafts
              WHERE request_id='00000000-0000-4000-8000-00000000d031');""") != "t":
                raise AssertionError("Contact-only test Store leaked into the daily market")
            contact_fixture = (ROOT / "infra/dev/testdata/contact-only-store.sql").read_text()
            sql(contact_fixture)
            if sql("""SELECT bool_and(shopping.has_grant(
              (SELECT provider_subject FROM identity.identity_links WHERE person_id=5), capability))
              AND shopping.site_operator((SELECT provider_subject FROM identity.identity_links WHERE person_id=5))
              FROM unnest(ARRAY['sourcing_manage','hub_receive','group_assign']) AS capabilities(capability);""") != "t":
                raise AssertionError("Synthetic Operator assisted-shopping permissions missing")
            sql((ROOT / "backend/internal/modules/shopping/testdata/quote_acceptance_verify.sql").read_text())
            sql("BEGIN;" + (ROOT / "backend/internal/modules/shopping/testdata/payment_verify.sql").read_text() + "ROLLBACK;")
            sql("BEGIN;" + (ROOT / "backend/internal/modules/shopping/testdata/group_lifecycle_verify.sql").read_text() + "ROLLBACK;")
            sql((ROOT / "infra/dev/demo/loyalty-programs.sql").read_text())
            support_demo = (ROOT / "infra/dev/demo/store-support-access.sql").read_text()
            support_check = """DO $$ DECLARE owner_id uuid; op_id uuid; c bigint; g jsonb; BEGIN
              SELECT provider_subject INTO STRICT owner_id FROM identity.identity_links WHERE person_id=1;
              SELECT provider_subject INTO STRICT op_id FROM identity.identity_links WHERE person_id=5;
              SELECT id INTO STRICT c FROM support.cases WHERE request_id='00000000-0000-4000-8000-00000000d0a2';
              IF identity.read_store_support_access(op_id,c) IS DISTINCT FROM '403'::jsonb THEN RAISE EXCEPTION 'Missing consent guard'; END IF;
              g:=identity.grant_store_support_access(owner_id,(SELECT store_id FROM commerce.orders WHERE id=(SELECT order_id FROM support.cases WHERE id=c)),c,5,gen_random_uuid(),300,'Synthetic review');
              IF g->>'state' IS DISTINCT FROM 'active' OR identity.read_store_support_access(op_id,c)->>'caseId' IS DISTINCT FROM c::text
              THEN RAISE EXCEPTION 'Synthetic support grant failed: %',g; END IF;
              IF identity.revoke_store_support_access(owner_id,(SELECT scope_id FROM identity.support_temporary_grants WHERE id=(g->>'id')::bigint),(g->>'id')::bigint,1,gen_random_uuid(),'Finished')->>'state' IS DISTINCT FROM 'revoked'
              OR identity.read_store_support_access(op_id,c) IS DISTINCT FROM '403'::jsonb THEN RAISE EXCEPTION 'Synthetic support revoke failed'; END IF;
            END $$;"""
            sql("BEGIN;" + support_demo + support_check + support_demo + "ROLLBACK;")
            def snapshot():
                return json.loads(sql("""SELECT json_build_object(
                  'stores',(SELECT count(*) FROM merchants.stores),
                  'published',(SELECT count(*) FROM merchants.published_stores),
                  'products',(SELECT count(*) FROM catalog.products),
                  'orders',(SELECT count(*) FROM commerce.orders),
                  'entries',(SELECT count(*) FROM finance.journal_entries));"""))

            related = sql("""SELECT jsonb_array_length(merchants.related_public_stores(
              (SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة')))=2;""")
            if related != "t":
                raise AssertionError("Synthetic Store association missing")
            points = sql("""SELECT count(*)=2 FROM merchants.public_store_discovery_locations p
              JOIN merchants.store_drafts d ON d.store_id=p.id
              WHERE (d.original_name='مخبز التجربة' AND p.latitude=15.3794 AND p.longitude=44.201)
                 OR (d.request_id='00000000-0000-4000-8000-00000000d002'
                   AND p.latitude=15.3694 AND p.longitude=44.191);""")
            if points != "t":
                raise AssertionError("Synthetic Store locations missing")
            if sql("""SELECT count(*)=2 AND bool_and(
              CASE WHEN b.id='00000000-0000-4000-8000-00000000d201' THEN s.available_qty=2
                   WHEN b.id='00000000-0000-4000-8000-00000000d202' THEN s.available_qty=8
                   ELSE false END)
              FROM merchants.available_pickup_branches b
              JOIN inventory.stock s ON s.branch_store_id=b.store_id AND s.branch_id=b.id
              JOIN merchants.store_drafts d ON d.store_id=b.store_id
              JOIN merchants.published_stores p ON p.id=d.store_id AND p.pickup_enabled
              WHERE d.request_id='00000000-0000-4000-8000-00000000d002';""") != "t":
                raise AssertionError("Synthetic pickup branches or stock missing")
            if sql("""SELECT merchants.public_store_business_contact(d.store_id) =
              '{"contactOnly":true,"phone":"+12025550101","whatsapp":"+12025550102"}'::jsonb
              AND EXISTS(SELECT FROM merchants.discoverable_stores p WHERE p.id=d.store_id)
              AND NOT EXISTS(SELECT FROM catalog.store_items i WHERE i.store_id=d.store_id)
              FROM merchants.store_drafts d WHERE d.request_id='00000000-0000-4000-8000-00000000d031';""") != "t":
                raise AssertionError("Synthetic contact-only profile missing")
            if sql("""SELECT merchants.public_store_preparation_estimate(store_id)->>'minutes'
              FROM merchants.store_drafts WHERE original_name='مخبز التجربة';""") != "25":
                raise AssertionError("Synthetic Store preparation estimate missing")
            if sql("""SELECT purchase_limit FROM catalog.store_items WHERE store_id=
              (SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة') ORDER BY id LIMIT 1;""") != "5":
                raise AssertionError("Synthetic purchase limit missing")
            if sql("""SELECT (merchants.owner_store_delivery_thresholds(
              (SELECT provider_subject FROM identity.identity_links WHERE person_id=1),
              (SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة'))
              @> '{"currency":"YER","effectiveMinimumMinor":1000,"effectiveFreeThresholdMinor":5000}'::jsonb);""") != "t":
                raise AssertionError("Synthetic Store delivery thresholds missing")
            if sql("""SELECT (finance.owner_delivery_funding(
              (SELECT provider_subject FROM identity.identity_links WHERE person_id=1),
              (SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة'),'YER')
              ->'versions'->0) @> '{"sponsor":"platform","consented":false,"activated":false}'::jsonb;""") != "t":
                raise AssertionError("Synthetic delivery funding proposal missing")
            if sql("""SELECT count(*) FROM catalog.store_items i JOIN merchants.store_drafts d ON d.store_id=i.store_id
              WHERE d.original_name='مخبز التجربة' AND catalog.offer_preparation_note_allowed(i.store_id,i.id);""") != "2":
                raise AssertionError("Synthetic food preparation permissions missing")
            if sql("""SELECT count(*)=2 FROM merchants.store_drafts d
              CROSS JOIN (VALUES ('newest'),('discounted')) k(key)
              CROSS JOIN LATERAL jsonb_array_elements(catalog.public_smart_collection(d.store_id,k.key,24)->'items') e
              WHERE d.original_name='مخبز التجربة' AND e->'entry'->>'kind'='measured';""") != "t":
                raise AssertionError("Synthetic measured smart collections missing")
            if sql("""SELECT EXISTS(SELECT FROM commerce.store_inquiries i JOIN commerce.order_messages m ON m.inquiry_id=i.id
              WHERE i.customer_id=7101 AND m.inquiry_item_id IN (SELECT item_id FROM catalog.variable_offer_terms));""") != "t":
                raise AssertionError("Synthetic measured Store inquiry missing")
            if sql("""SELECT count(*) FROM commerce.order_message_visuals v
              JOIN commerce.order_messages m ON m.id=v.message_id
              WHERE m.request_id IN ('00000000-0000-4000-8000-00000000d006','00000000-0000-4000-8000-00000000d007');""") != "2":
                raise AssertionError("Synthetic inquiry visuals missing")
            if sql("""SELECT count(*)=2 AND count(*) FILTER (WHERE state='pending')=1
              AND count(*) FILTER (WHERE state='delivered' AND read_at IS NULL)=1
              FROM notifications.basket_reminders WHERE customer_id=7101
                AND request_id IN ('00000000-0000-4000-8000-00000000d008','00000000-0000-4000-8000-00000000d009');""") != "t":
                raise AssertionError("Synthetic basket reminder scenarios missing")
            if sql("""SELECT count(*)=1 AND bool_and(p.reminder_seconds=300
              AND p.accept_escalation_seconds=900 AND p.pickup_escalation_seconds=3600)
              FROM commerce.order_attention_policy_head h JOIN commerce.order_attention_policies p
                ON p.version=h.version WHERE h.singleton;""") != "t":
                raise AssertionError("Synthetic order attention policy missing")
            if sql("""SELECT count(*)=1 AND bool_and(p.customer_pending AND p.customer_accepted
              AND NOT p.customer_ready AND p.merchant_reject_pending)
              FROM commerce.order_cancellation_policy_head h JOIN commerce.order_cancellation_policies p
                ON p.version=h.version WHERE h.singleton;""") != "t":
                raise AssertionError("Synthetic order cancellation policy missing")
            if sql("""SELECT version=1 AND roles=ARRAY['manager']::text[]
              AND maximum_invitation_seconds=3600 AND maximum_access_seconds=86400
              FROM identity.staff_policies ORDER BY version DESC LIMIT 1;""") != "t":
                raise AssertionError("Synthetic staff policy missing")
            operator = subjects["operator"]
            customer = subjects["customer"]
            sql(f"""DO $$ DECLARE v bigint; receipt jsonb; BEGIN
              SELECT version INTO STRICT v FROM commerce.order_attention_policy_head WHERE singleton;
              IF commerce.publish_order_attention_policy('{customer}',
                '00000000-0000-4000-8000-00000000d00b',v,400,1000,4000)<>'404'::jsonb THEN
                RAISE EXCEPTION 'Customer published Operator policy'; END IF;
              receipt:=commerce.publish_order_attention_policy('{operator}',
                '00000000-0000-4000-8000-00000000d00b',v,400,1000,4000);
              IF (receipt->>'version')::bigint<>v+1 OR
                commerce.publish_order_attention_policy('{operator}',
                  '00000000-0000-4000-8000-00000000d00b',v,400,1000,4000)<>receipt THEN
                RAISE EXCEPTION 'Order attention policy edit or replay failed'; END IF;
            END $$;""")
            sql(f"""DO $$ DECLARE v bigint; receipt jsonb; BEGIN
              SELECT version INTO STRICT v FROM commerce.order_cancellation_policy_head WHERE singleton;
              IF commerce.publish_cancellation_policy('{customer}',
                '00000000-0000-4000-8000-00000000d00d',v,false,true,true,false)<>'404'::jsonb THEN
                RAISE EXCEPTION 'Customer published Operator cancellation policy'; END IF;
              receipt:=commerce.publish_cancellation_policy('{operator}',
                '00000000-0000-4000-8000-00000000d00d',v,false,true,true,false);
              IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' OR coalesce((receipt->>'version')::bigint,0)<=v
                OR receipt->'customerPending' IS DISTINCT FROM 'false'::jsonb
                OR receipt->'customerAccepted' IS DISTINCT FROM 'true'::jsonb
                OR receipt->'customerReady' IS DISTINCT FROM 'true'::jsonb
                OR receipt->'merchantRejectPending' IS DISTINCT FROM 'false'::jsonb
                OR commerce.publish_cancellation_policy('{operator}',
                  '00000000-0000-4000-8000-00000000d00d',v,false,true,true,false) IS DISTINCT FROM receipt
                OR commerce.publish_cancellation_policy('{operator}',
                  '00000000-0000-4000-8000-00000000d00d',v,true,true,true,false) IS DISTINCT FROM '409'::jsonb
              THEN RAISE EXCEPTION 'Order cancellation policy edit or replay failed'; END IF;
            END $$;""")
            sql(f"""DO $$ DECLARE r jsonb; BEGIN
              r:=identity.staff_request('{operator}','publish',NULL,NULL,jsonb_build_object(
                'requestId','00000000-0000-4000-8000-00000000d017','expectedVersion',1,
                'roles','[]'::jsonb,'maximumInvitationSeconds',0,'maximumAccessSeconds',0));
              IF (r->>'version')::bigint IS DISTINCT FROM 2 THEN
                RAISE EXCEPTION 'Staff policy edit failed'; END IF;
            END $$;""")
            before = snapshot()
            balance = sql("""SELECT coalesce(sum(balance_minor),0) FROM finance.accounts
              WHERE owner_type='customer' AND owner_id=7101 AND account_kind='available';""")
            if balance != "9010":
                raise AssertionError(f"Unexpected available customer balance: {balance}")
            if before["stores"] != 4 or before["published"] != 3 or before["products"] != 5 or before["orders"] != 3:
                raise AssertionError(f"Unexpected initial market: {before}")
            safety = (ROOT / "infra/dev/demo/order-safety.sql").read_text()
            safety_review = """DO $$ DECLARE target bigint; hold bigint; op uuid; r jsonb; BEGIN
              SELECT id INTO STRICT target FROM commerce.orders
               WHERE customer_person_id=7101 AND request_id='00000000-0000-4000-8000-00000000d043';
              SELECT l.provider_subject INTO STRICT op FROM identity.identity_links l WHERE l.person_id=5;
              SELECT id INTO STRICT hold FROM commerce.order_safety_commands WHERE order_id=target AND version=1;
              IF NOT commerce.order_safety_active(target) THEN RAISE EXCEPTION 'Safety scenario missing'; END IF;
              r:=support.resolve_order_safety(op,hold,gen_random_uuid(),'مراجعة مكتملة');
              IF r->>'state' IS DISTINCT FROM 'resolved' THEN RAISE EXCEPTION 'Safety review failed'; END IF;
              r:=commerce.command_order_safety(op,target,1,gen_random_uuid(),'release','استئناف تجريبي');
              IF r->>'version' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'Safety release failed'; END IF;
            END $$;"""
            safety_replay = """DO $$ BEGIN
              IF (SELECT count(*) FROM commerce.order_safety_commands c JOIN commerce.orders o ON o.id=c.order_id
               WHERE o.customer_person_id=7101 AND o.request_id='00000000-0000-4000-8000-00000000d043')<>2
              THEN RAISE EXCEPTION 'Safety replay changed the reviewed order'; END IF;
            END $$;"""
            sql("BEGIN;" + safety + safety + safety_review + safety + safety_replay + "ROLLBACK;")
            ownership = (ROOT / "infra/dev/demo/store-ownership-transfer.sql").read_text()
            ownership_check = """DO $$ DECLARE op uuid; old_owner bigint; new_owner bigint; shop bigint;
              evidence jsonb; r jsonb; req uuid:=gen_random_uuid(); BEGIN
              SELECT provider_subject INTO STRICT op FROM identity.identity_links WHERE person_id=5;
              SELECT merchant_id INTO STRICT old_owner FROM merchants.store_owners o JOIN merchants.store_drafts d
               ON d.store_id=o.store_id WHERE d.original_name='مخبز التجربة';
              SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
              SELECT id INTO STRICT new_owner FROM merchants.merchants WHERE person_id=7101 AND state='active';
              evidence:=jsonb_build_object('operatorConfirmed',true,
               'obligationsSnapshot',finance.store_transfer_obligations(shop,old_owner)::text);
              r:=merchants.transfer_store_ownership(op,shop,req,0,old_owner,new_owner,evidence,'Synthetic review');
              IF r->>'revision' IS DISTINCT FROM '1' OR r->>'operatorConfirmed' IS DISTINCT FROM 'true'
               OR r->>'obligationsSnapshot' IS DISTINCT FROM evidence->>'obligationsSnapshot'
              THEN RAISE EXCEPTION 'Synthetic direct ownership transfer failed: %',r; END IF;
              IF to_regprocedure('merchants.propose_store_transfer(uuid,bigint,uuid,bigint,bigint,bigint,uuid,uuid,uuid,text,text)') IS NOT NULL
              THEN RAISE EXCEPTION 'Obsolete ownership proposal procedure remains'; END IF;
              END $$;"""
            ownership_replay = """DO $$ BEGIN
              IF (SELECT count(*) FROM merchants.store_ownership_transfers)<>1 OR NOT EXISTS(
               SELECT FROM merchants.store_owners o JOIN merchants.store_drafts d ON d.store_id=o.store_id
               JOIN merchants.merchants m ON m.id=o.merchant_id WHERE d.original_name='مخبز التجربة' AND m.person_id=7101)
              THEN RAISE EXCEPTION 'Synthetic ownership replay changed transfer'; END IF;
              END $$;"""
            sql("BEGIN;" + ownership + ownership + ownership_check + ownership + ownership_replay + "ROLLBACK;")
            cod = (ROOT / "infra/dev/demo/cod-discrepancy.sql").read_text()
            cod_checks = f"""DO $$ DECLARE exact_order bigint; discrepancy_order bigint; due bigint;
              captain uuid; receipt jsonb; report jsonb; BEGIN
              SELECT provider_subject INTO STRICT captain FROM identity.identity_links WHERE person_id=7102;
              SELECT id,total_minor INTO STRICT exact_order,due FROM commerce.orders
                WHERE customer_person_id=7101 AND request_id='00000000-0000-4000-8000-00000000d092';
              SELECT id INTO STRICT discrepancy_order FROM commerce.orders
                WHERE customer_person_id=7101 AND request_id='00000000-0000-4000-8000-00000000d093';
              IF NOT EXISTS(SELECT FROM jsonb_array_elements(
                finance.list_captain_cod_custody(captain)->'pendingOrders') e
                WHERE (e->>'orderId')::bigint=exact_order AND (e->>'totalMinor')::bigint=due)
                OR NOT EXISTS(SELECT FROM jsonb_array_elements(
                  finance.list_captain_cod_custody(captain)->'pendingOrders') e
                  WHERE (e->>'orderId')::bigint=discrepancy_order)
              THEN RAISE EXCEPTION 'Synthetic COD pending readback failed'; END IF;
              receipt:=finance.record_cod_collection_actual(captain,exact_order,
                '00000000-0000-4000-8000-00000000d095',due);
              report:=finance.report_cod_discrepancy(captain,discrepancy_order,
                '00000000-0000-4000-8000-00000000d096',0);
              IF receipt->>'orderId' IS DISTINCT FROM exact_order::text OR
                report->>'orderId' IS DISTINCT FROM discrepancy_order::text OR
                report->>'netCashMinor' IS DISTINCT FROM '0' OR
                EXISTS(SELECT FROM finance.cod_custody WHERE order_id=discrepancy_order)
                OR EXISTS(SELECT FROM jsonb_array_elements(
                  finance.list_captain_cod_custody(captain)->'pendingOrders') e
                  WHERE (e->>'orderId')::bigint IN (exact_order,discrepancy_order))
                OR NOT EXISTS(SELECT FROM jsonb_array_elements(
                  finance.list_captain_cod_custody(captain)->'discrepancies') e
                  WHERE (e->>'orderId')::bigint=discrepancy_order)
              THEN RAISE EXCEPTION 'Synthetic COD acceptance failed: %, %',receipt,report; END IF;
              END $$;"""
            cod_replay = """DO $$ BEGIN
              IF (SELECT count(*) FROM finance.cod_discrepancies d JOIN commerce.orders o ON o.id=d.order_id
                WHERE o.customer_person_id=7101 AND o.request_id='00000000-0000-4000-8000-00000000d093')<>1
              THEN RAISE EXCEPTION 'Synthetic COD replay lost report'; END IF;
              END $$;"""
            sql("BEGIN;" + cod + cod + cod_checks + cod + cod_replay + "ROLLBACK;")
            custody = (ROOT / "infra/dev/demo/custody-return.sql").read_text()
            custody_request = """DO $$ DECLARE target bigint; rev bigint; captain uuid; r jsonb; BEGIN
              SELECT id,revision INTO STRICT target,rev FROM commerce.orders WHERE customer_person_id=7101
                AND request_id='00000000-0000-4000-8000-00000000d070';
              SELECT provider_subject INTO STRICT captain FROM identity.identity_links WHERE person_id=7102;
              IF NOT commerce.order_safety_active(target) OR
                (SELECT stage FROM fulfillment.deliveries WHERE order_id=target)<>'picked_up'
              THEN RAISE EXCEPTION 'Custody scenario missing'; END IF;
              r:=fulfillment.command_store_custody_return(captain,target,NULL,rev,gen_random_uuid(),
                'request','طلب إرجاع تجريبي');
              IF r->>'action' IS DISTINCT FROM 'request' THEN RAISE EXCEPTION 'Custody request failed %',r; END IF;
            END $$;"""
            custody_confirm = """DO $$ DECLARE target bigint; rev bigint; merchant uuid; r jsonb; BEGIN
              SELECT id,revision INTO STRICT target,rev FROM commerce.orders WHERE customer_person_id=7101
                AND request_id='00000000-0000-4000-8000-00000000d070';
              SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
              SELECT store_id INTO STRICT rev FROM commerce.orders WHERE id=target;
              r:=fulfillment.command_store_custody_return(merchant,target,rev,
                (SELECT revision FROM commerce.orders WHERE id=target),gen_random_uuid(),'confirm','استلام تجريبي');
              IF r->>'action' IS DISTINCT FROM 'confirm' OR NOT commerce.order_safety_active(target)
                OR (SELECT stage FROM fulfillment.deliveries WHERE order_id=target)<>'returned'
              THEN RAISE EXCEPTION 'Custody confirmation failed %',r; END IF;
            END $$;"""
            custody_replay = """DO $$ DECLARE target bigint; BEGIN
              SELECT id INTO STRICT target FROM commerce.orders WHERE customer_person_id=7101
                AND request_id='00000000-0000-4000-8000-00000000d070';
              IF (SELECT count(*) FROM fulfillment.store_custody_return_events WHERE order_id=target)<>2
                OR NOT commerce.order_safety_active(target)
                OR (SELECT stage FROM fulfillment.deliveries WHERE order_id=target)<>'returned'
              THEN RAISE EXCEPTION 'Custody replay changed the returned order'; END IF;
            END $$;"""
            sql("BEGIN;" + custody + custody + custody_request + custody + custody_confirm + custody + custody_replay + "ROLLBACK;")
            merchant = subjects["merchant"]
            # Consent is exercised in a rolled-back transaction. Replay must
            # preserve the original pending proposal and its financial facts.
            sql(f"""BEGIN; DO $$ DECLARE o bigint; p uuid; r jsonb; BEGIN
              SELECT order_id,id INTO STRICT o,p FROM commerce.order_item_removal_proposals
                WHERE id='00000000-0000-4000-8000-00000000d011';
              IF commerce.read_order_item_removal('{customer}',o,NULL)->>'state' IS DISTINCT FROM 'pending'
                OR commerce.read_order_item_removal('{merchant}',o,NULL) IS DISTINCT FROM '404'::jsonb
                OR commerce.decide_order_item_removal('{merchant}',o,p,2,
                  '00000000-0000-4000-8000-00000000d012',true) IS DISTINCT FROM '404'::jsonb
              THEN RAISE EXCEPTION 'Market item removal authorization failed'; END IF;
              r:=commerce.decide_order_item_removal('{customer}',o,p,2,
                '00000000-0000-4000-8000-00000000d012',true);
              IF r->>'state' IS DISTINCT FROM 'accepted'
                OR commerce.decide_order_item_removal('{customer}',o,p,2,
                  '00000000-0000-4000-8000-00000000d012',true) IS DISTINCT FROM r
                OR (SELECT count(*) FROM commerce.effective_order_items WHERE order_id=o)<>1
                OR (SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=o)>=
                   (SELECT total_minor FROM commerce.orders WHERE id=o)
              THEN RAISE EXCEPTION 'Market item removal consent or replay failed'; END IF;
              END $$; ROLLBACK;""")
            sql(f"""DO $$ DECLARE s bigint; a bigint; r bigint; receipt jsonb; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts
                WHERE request_id='00000000-0000-4000-8000-00000000d002';
              SELECT service_area_id,revision INTO STRICT a,r FROM merchants.store_branches
                WHERE store_id=s AND id='00000000-0000-4000-8000-00000000d201';
              IF merchants.save_pickup_branch('{customer}',s,'00000000-0000-4000-8000-00000000d201',
                r,'فرع السوق الأول','شارع السوق، المبنى الأول',a,false,true) IS DISTINCT FROM '404'::jsonb
                THEN RAISE EXCEPTION 'Customer edited pickup branch'; END IF;
              receipt:=merchants.save_pickup_branch('{merchant}',s,'00000000-0000-4000-8000-00000000d201',
                r,'فرع السوق الأول','شارع السوق، المبنى الأول',a,false,true);
              IF receipt->'enabled' IS DISTINCT FROM 'false'::jsonb
                THEN RAISE EXCEPTION 'Merchant pickup branch edit failed'; END IF;
            END $$;""")
            # Exercise the same unpaid order through the Customer and Merchant
            # permissions, then cancel it twice and verify a single stock release.
            sql(f"""DO $$ DECLARE o bigint; s bigint; stock_key uuid; qty integer; j bigint; BEGIN
              SELECT id,store_id INTO STRICT o,s FROM commerce.orders
                WHERE request_id='00000000-0000-4000-8000-00000000d00e' AND customer_person_id=7101
                  AND status='pending' AND revision=1;
              IF commerce.order_cancellation_preview('{customer}',o,NULL)->>'effect' IS DISTINCT FROM 'unpaid'
                OR commerce.order_cancellation_preview('{merchant}',o,s)->>'reason' IS DISTINCT FROM 'allowed'
                OR commerce.cancel_customer_order('{merchant}',o,1)<>0
                OR commerce.transition_store_order('{customer}',s,o,1,'reject')<>0 THEN
                RAISE EXCEPTION 'Pending market cancellation permissions failed'; END IF;
              SELECT stock_id INTO STRICT stock_key FROM commerce.order_items WHERE order_id=o;
              SELECT available_qty INTO STRICT qty FROM inventory.stock WHERE id=stock_key;
              SELECT count(*) INTO j FROM finance.journal_entries;
              IF commerce.cancel_customer_order('{customer}',o,1)<>2 THEN
                RAISE EXCEPTION 'Market cancellation failed'; END IF;
              IF commerce.cancel_customer_order('{customer}',o,1)<>2 THEN
                RAISE EXCEPTION 'Market cancellation replay failed'; END IF;
              IF (SELECT available_qty FROM inventory.stock WHERE id=stock_key)<>qty+1
                OR (SELECT count(*) FROM inventory.movements WHERE order_id=o AND kind='release')<>1
                OR (SELECT count(*) FROM finance.journal_entries)<>j
                OR (SELECT financial_effect FROM commerce.order_cancellation_decisions WHERE order_id=o)
                  IS DISTINCT FROM 'unpaid' THEN
                RAISE EXCEPTION 'Market cancellation or replay changed resources'; END IF;
            END $$;""")
            sql(f"""DO $$ DECLARE s bigint; i bigint; r bigint; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts
                WHERE request_id='00000000-0000-4000-8000-00000000d002';
              SELECT id,revision INTO STRICT i,r FROM catalog.store_items WHERE store_id=s ORDER BY id LIMIT 1;
              IF catalog.update_item('{merchant}',s,i,r,777,'YER',true) <> r+1 THEN RAISE EXCEPTION 'price edit failed'; END IF;
              SELECT consent_revision INTO r FROM merchants.store_drafts WHERE store_id=s;
              IF merchants.set_marketplace_consent('{merchant}',s,r,false)<=0 THEN RAISE EXCEPTION 'consent edit failed'; END IF;
              SELECT search_indexing_revision INTO r FROM merchants.store_drafts WHERE store_id=s;
              IF merchants.set_store_search_indexing('{merchant}',s,r,false)<=0 THEN RAISE EXCEPTION 'index edit failed'; END IF;
            END $$;""")
            sql(f"""DO $$ DECLARE s bigint; i bigint; r bigint; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
              SELECT id,revision INTO STRICT i,r FROM catalog.store_items WHERE store_id=s ORDER BY id LIMIT 1;
              IF catalog.set_offer_purchase_limit('{merchant}',s,i,r,NULL)<>r+1 THEN
                RAISE EXCEPTION 'Purchase limit removal failed'; END IF;
            END $$;""")
            if sql("""SELECT cardinality(i.complementary_items)=1 FROM catalog.store_items i
              JOIN merchants.store_drafts d ON d.store_id=i.store_id
              WHERE d.original_name='مخبز التجربة' ORDER BY i.id LIMIT 1;""") != "t":
                raise AssertionError("Synthetic complement selection missing")
            sql(f"""DO $$ DECLARE s bigint; i bigint; r bigint; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
              SELECT id,revision INTO STRICT i,r FROM catalog.store_items WHERE store_id=s ORDER BY id LIMIT 1;
              IF catalog.set_offer_complements('{merchant}',s,i,r,ARRAY[]::bigint[])<>r+1 THEN
                RAISE EXCEPTION 'Complement removal failed'; END IF;
            END $$;""")
            sql(f"""DO $$ DECLARE s bigint; current jsonb; result jsonb; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
              current:=merchants.owner_store_delivery_thresholds('{merchant}',s);
              result:=merchants.save_store_delivery_thresholds('{merchant}',s,gen_random_uuid(),
                (current->>'version')::bigint,(current->>'platformVersion')::bigint,'YER',1200,5000);
              IF result->>'minimumMinor' IS DISTINCT FROM '1200' THEN RAISE EXCEPTION 'Threshold edit failed'; END IF;
            END $$;""")
            sql(f"""DO $$ DECLARE v uuid:='00000000-0000-4000-8000-00000000d016'; r jsonb; BEGIN
              r:=finance.consent_delivery_funding('{merchant}',
                (SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة'),v);
              IF r->>'evidenceRef' IS NULL THEN RAISE EXCEPTION 'Funding consent failed'; END IF;
              r:=finance.activate_delivery_funding('{operator}',v,gen_random_uuid());
              IF r->>'evidenceRef' IS NULL THEN RAISE EXCEPTION 'Funding activation failed'; END IF;
            END $$;""")
            # Local edits and consent withdrawal must survive scenario replay.
            customer = subjects["customer"]
            sql(f"""DO $$ DECLARE s bigint; i bigint; state jsonb; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
              SELECT id INTO STRICT i FROM catalog.store_items WHERE store_id=s ORDER BY id LIMIT 1;
              state:=catalog.owner_offer_preparation_note('{merchant}',s,i);
              state:=catalog.save_offer_preparation_note('{merchant}',s,i,gen_random_uuid(),
                (state->>'revision')::bigint,state->>'identityVersion',false);
              IF state->>'enabled' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'Food permission edit failed'; END IF;
            END $$;""")
            sql(f"""DO $$ DECLARE pending bigint; delivered bigint; BEGIN
              SELECT id INTO STRICT pending FROM notifications.basket_reminders
                WHERE customer_id=7101 AND request_id='00000000-0000-4000-8000-00000000d009';
              SELECT id INTO STRICT delivered FROM notifications.basket_reminders
                WHERE customer_id=7101 AND request_id='00000000-0000-4000-8000-00000000d008';
              IF notifications.cancel_basket_reminder('{customer}',pending)->>'state' IS DISTINCT FROM 'cancelled'
                OR notifications.read_basket_reminder('{customer}',delivered)->>'read' IS DISTINCT FROM 'true'
              THEN RAISE EXCEPTION 'Reminder scenario edit failed'; END IF;
            END $$;""")
            sql(f"""DO $$ DECLARE s bigint; state jsonb; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts
                WHERE request_id='00000000-0000-4000-8000-00000000d031';
              state:=merchants.set_store_business_contact('{merchant}',s,gen_random_uuid(),1,true,NULL,'+12025550102');
              IF state->>'revision' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'Contact edit failed'; END IF;
            END $$;""")
            sql(f"""DO $$ DECLARE s bigint; state jsonb; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
              state:=merchants.save_store_preparation_estimate('{merchant}',s,gen_random_uuid(),1,35);
              IF state->>'revision' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'Preparation edit failed'; END IF;
            END $$;""")
            earning_demo = (ROOT / "infra/dev/demo/loyalty-earning.sql").read_text()
            refunded_review = (ROOT / "backend/internal/modules/discovery/testdata/refunded_delivery_review_verify.sql").read_text()
            # A newer approved wallet must receive the new transfer, and replay
            # must preserve that original transfer even if the wallet changes.
            wallet_fixture = """SET LOCAL session_replication_role=replica;
              INSERT INTO finance.synthetic_wallet_bindings(provider,wallet_ref,role,person_id)
                VALUES('synthetic-a','00000000-0000-4000-8000-00000000d0e2','customer',7101);
              INSERT INTO finance.synthetic_wallet_versions(role,person_id,provider,version,wallet_ref,request_id)
                VALUES('customer',7101,'synthetic-a',1,'00000000-0000-4000-8000-00000000d0e2',gen_random_uuid());
              SET LOCAL session_replication_role=origin;"""
            wallet_change = """SET LOCAL session_replication_role=replica;
              INSERT INTO finance.synthetic_wallet_bindings(provider,wallet_ref,role,person_id)
                VALUES('synthetic-a','00000000-0000-4000-8000-00000000d0e3','customer',7101);
              INSERT INTO finance.synthetic_wallet_versions(role,person_id,provider,version,wallet_ref,request_id)
                VALUES('customer',7101,'synthetic-a',2,'00000000-0000-4000-8000-00000000d0e3',gen_random_uuid());
              SET LOCAL session_replication_role=origin;"""
            sql("BEGIN;" + wallet_fixture + earning_demo + wallet_change + earning_demo + """DO $$ BEGIN
              IF (SELECT count(*) FROM promotions.completed_loyalty_earnings e
                JOIN commerce.orders o ON o.id=e.order_id
                WHERE o.request_id='00000000-0000-4000-8000-00000000d0b0'
                  AND e.outcome='earned' AND e.points>0) <> 1
              THEN RAISE EXCEPTION 'Synthetic loyalty earning did not replay exactly once'; END IF;
              IF NOT EXISTS(SELECT FROM finance.synthetic_topups WHERE provider='synthetic-a'
                AND transfer_ref='00000000-0000-4000-8000-00000000d0b4'
                AND wallet_ref='00000000-0000-4000-8000-00000000d0e2')
              THEN RAISE EXCEPTION 'Synthetic loyalty top-up used a retired wallet'; END IF;
            END $$;""" + refunded_review + "ROLLBACK;")
            if sql("""SELECT count(*) FROM promotions.loyalty_program_revisions WHERE active
              AND currency='YER' AND revision=1;""") != "2":
                raise AssertionError("Synthetic loyalty programs missing")
            sql(f"""DO $$ DECLARE s bigint; p jsonb; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
              p:=promotions.write_loyalty_program('{merchant}',gen_random_uuid(),'store',s,1,false,'YER',1,1000,ARRAY[s],'store');
              IF p->>'revision' <> '2' THEN RAISE EXCEPTION 'Loyalty stop failed'; END IF;
            END $$;""")
            intake = (ROOT / "infra/dev/demo/store-order-intake.sql").read_text().replace("@operator", str(operator))
            sql(intake)
            sql(delivery)
            sql(staff_policy)
            sql(market)
            sql((ROOT / "infra/dev/demo/loyalty-programs.sql").read_text())
            if sql("""SELECT NOT active AND revision=2 FROM promotions.loyalty_program_revisions
              WHERE program_scope='store' AND store_id=(SELECT store_id FROM merchants.store_drafts
                WHERE original_name='مخبز التجربة') ORDER BY revision DESC LIMIT 1;""") != "t":
                raise AssertionError("Market replay overwrote loyalty program edits")
            sql(intake)
            if sql("""SELECT NOT accepting_orders FROM merchants.published_stores
              WHERE id=(SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة');""") != "t":
                raise AssertionError("Market replay restored suspended Store intake")
            sql(f"""DO $$ DECLARE s bigint; state jsonb; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
              state:=merchants.set_store_suspension('{operator}',s,gen_random_uuid(),1,'active','استعادة تجريبية');
              IF state->>'state' IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'Intake restoration failed'; END IF;
            END $$;""")
            sql(intake)
            if sql("""SELECT accepting_orders FROM merchants.published_stores
              WHERE id=(SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة');""") != "t":
                raise AssertionError("Scenario replay overwrote Store intake restoration")
            if sql("""SELECT merchants.public_store_business_contact(store_id) =
              '{"contactOnly":true,"phone":null,"whatsapp":"+12025550102"}'::jsonb
              FROM merchants.store_drafts WHERE request_id='00000000-0000-4000-8000-00000000d031';""") != "t":
                raise AssertionError("Market replay restored a revoked public contact")
            if sql("""SELECT merchants.public_store_preparation_estimate(store_id)->>'minutes'
              FROM merchants.store_drafts WHERE original_name='مخبز التجربة';""") != "35":
                raise AssertionError("Market replay overwrote the Store preparation estimate")
            if sql("""SELECT NOT catalog.offer_preparation_note_allowed(i.store_id,i.id)
              FROM catalog.store_items i JOIN merchants.store_drafts d ON d.store_id=i.store_id
              WHERE d.original_name='مخبز التجربة' ORDER BY i.id LIMIT 1;""") != "t":
                raise AssertionError("Market replay restored revoked food preparation permission")
            if sql("""SELECT finance.checkout_delivery_funding(
              (SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة'),'YER')
              ->>'versionId';""") != "00000000-0000-4000-8000-00000000d016":
                raise AssertionError("Market replay changed delivery funding consent")
            if sql("""SELECT minimum_minor FROM merchants.store_delivery_threshold_policies
              WHERE store_id=(SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة')
              ORDER BY version DESC LIMIT 1;""") != "1200":
                raise AssertionError("Market replay overwrote Store delivery thresholds")
            if sql("""SELECT NOT EXISTS(SELECT FROM commerce.order_item_removal_decisions d
              WHERE d.proposal_id='00000000-0000-4000-8000-00000000d011')
              AND EXISTS(SELECT FROM commerce.order_item_removal_proposals p
                WHERE p.id='00000000-0000-4000-8000-00000000d011');""") != "t":
                raise AssertionError("Market replay changed item removal consent")
            if sql("""SELECT NOT enabled AND pickup_public FROM merchants.store_branches
              WHERE id='00000000-0000-4000-8000-00000000d201';""") != "t":
                raise AssertionError("Market replay restored the disabled pickup branch")
            if sql("""SELECT status='cancelled' AND revision=2
              AND (SELECT count(*) FROM inventory.movements m WHERE m.order_id=o.id AND m.kind='release')=1
              AND (SELECT count(*) FROM commerce.order_cancellation_decisions d WHERE d.order_id=o.id)=1
              FROM commerce.orders o WHERE request_id='00000000-0000-4000-8000-00000000d00e';""") != "t":
                raise AssertionError("Market replay changed the cancellation decision")
            if sql("""SELECT version=2 AND cardinality(roles)=0
              FROM identity.staff_policies ORDER BY version DESC LIMIT 1;""") != "t":
                raise AssertionError("Market replay overwrote staff policy")
            if sql("""SELECT p.reminder_seconds=400 AND p.accept_escalation_seconds=1000
              AND p.pickup_escalation_seconds=4000 AND
                (SELECT count(*) FROM commerce.order_attention_policies)=2
              FROM commerce.order_attention_policy_head h JOIN commerce.order_attention_policies p
                ON p.version=h.version WHERE h.singleton;""") != "t":
                raise AssertionError("Market replay overwrote the order attention policy")
            if sql("""SELECT NOT p.customer_pending AND p.customer_accepted AND p.customer_ready
              AND NOT p.merchant_reject_pending AND
                (SELECT count(*) FROM commerce.order_cancellation_policies)=2
              FROM commerce.order_cancellation_policy_head h JOIN commerce.order_cancellation_policies p
                ON p.version=h.version WHERE h.singleton;""") != "t":
                raise AssertionError("Market replay overwrote the order cancellation policy")
            if sql("""SELECT count(*)=2 AND count(*) FILTER (WHERE state='cancelled')=1
              AND count(*) FILTER (WHERE state='delivered' AND read_at IS NOT NULL)=1
              FROM notifications.basket_reminders WHERE customer_id=7101
                AND request_id IN ('00000000-0000-4000-8000-00000000d008','00000000-0000-4000-8000-00000000d009');""") != "t":
                raise AssertionError("Market replay changed reminder consent or read state")
            if sql("""SELECT cardinality(i.complementary_items)=0 FROM catalog.store_items i
              JOIN merchants.store_drafts d ON d.store_id=i.store_id
              WHERE d.original_name='مخبز التجربة' ORDER BY i.id LIMIT 1;""") != "t":
                raise AssertionError("Replay restored removed complements")
            if sql("""SELECT purchase_limit IS NULL FROM catalog.store_items WHERE store_id=
              (SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة') ORDER BY id LIMIT 1;""") != "t":
                raise AssertionError("Replay restored removed purchase limit")
            if snapshot() != before:
                raise AssertionError("Replay duplicated market records")
            reservations = (ROOT / "infra/dev/demo/reservations.sql").read_text()
            reservation_content = with_demo_media_assets(
                (ROOT / "infra/dev/demo/reservations-content.sql").read_text(), ROOT)
            sql(reservations)
            sql(reservation_content)
            sql(reservations)
            sql(reservation_content)
            if sql("""SELECT count(*)=2 FROM content.banners b
              WHERE b.placement='reservations' AND b.status='published' AND b.destination_kind='reservation_offer'
              AND EXISTS(SELECT FROM content.banner_image_history h WHERE h.banner_id=b.id AND h.digest<>'')
              AND (SELECT count(*) FROM content.banner_creations c WHERE c.banner_id=b.id)=1;""") != "t":
                raise AssertionError("Reservation banners are missing or their image receipts are invalid")
            if sql("""SELECT count(*)=1 FROM content.discovery_reels r
              WHERE r.target_type='reservation_offer' AND r.status='published' AND r.rights_confirmed
                AND octet_length(r.video_data)<=5242880
                AND content.reel_destination_eligible(r.store_id,r.target_type,r.target_id)
                AND EXISTS(SELECT FROM jsonb_array_elements(content.list_published_reels(ARRAY['reservation_offer'],20)) p
                  WHERE (p->>'id')::bigint=r.id);""") != "t":
                raise AssertionError("Reservation Reel is missing or not publicly eligible")
            result = sql("""SELECT i.price_minor=777 AND NOT d.marketplace_consent AND NOT d.search_indexing_enabled
              FROM merchants.store_drafts d JOIN catalog.store_items i ON i.store_id=d.store_id
              WHERE d.request_id='00000000-0000-4000-8000-00000000d002' ORDER BY i.id LIMIT 1;""")
            if result != "t":
                raise AssertionError("Replay overwrote market edits")
            sql(f"""DO $$ DECLARE s bigint; r bigint; BEGIN
              SELECT store_id INTO STRICT s FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
              SELECT revision INTO STRICT r FROM merchants.store_business_versions WHERE merchant_id=
                (SELECT merchant_id FROM merchants.store_owners WHERE store_id=s);
              IF merchants.change_store_business_link('{merchant}',s,NULL,'unlink',r,gen_random_uuid())<=r THEN
                RAISE EXCEPTION 'Business unlink failed'; END IF;
            END $$;""")
            sql(staff_policy)
            sql(market)
            sql((ROOT / "infra/dev/demo/loyalty-programs.sql").read_text())
            if sql("""SELECT count(*) FROM merchants.store_business_members WHERE store_id=
              (SELECT store_id FROM merchants.store_drafts WHERE original_name='مخبز التجربة');""") != "0":
                raise AssertionError("Replay restored an explicitly removed Store association")
            # The original delivery scenario must also preserve revoked consent.
            sql(f"""DO $$ DECLARE s bigint; r bigint; BEGIN
              SELECT store_id,consent_revision INTO STRICT s,r FROM merchants.store_drafts
                WHERE original_name='مخبز التجربة';
              IF merchants.set_marketplace_consent('{merchant}',s,r,false)<=0 THEN RAISE EXCEPTION 'consent edit failed'; END IF;
            END $$;""")
            sql(delivery)
            if sql("SELECT marketplace_consent FROM merchants.store_drafts WHERE original_name='مخبز التجربة';") != "f":
                raise AssertionError("Delivery replay restored revoked consent")
            tips = (ROOT / "infra/dev/demo/captain-tip.sql").read_text()
            sql(tips)
            sql(tips)
            ratings = (ROOT / "infra/dev/demo/ride-rating-appeal.sql").read_text()
            sql(ratings)
            sql(ratings)
            if sql("SELECT rating FROM mobility.rides WHERE customer_person_id=7101 AND status='completed';") != "4":
                raise AssertionError("Ride rating replay changed the recorded score")
            if sql("SELECT count(*) FROM mobility.rides WHERE customer_person_id=7101 AND status='completed';") != "1":
                raise AssertionError("Tip scenario did not retain one completed ride")
            fares = (ROOT / "infra/dev/demo/ride-offers.sql").read_text()
            sql(fares)
            sql(fares)
            if sql("SELECT count(*) FROM mobility.rides WHERE request_id='00000000-0000-4000-8000-00000000d005';") != "1":
                raise AssertionError("Fare scenario replay duplicated the ride")
            shifts = (ROOT / "infra/dev/demo/captain-shift.sql").read_text()
            sql(shifts)
            sql(f"""DO $$ DECLARE s bigint; r integer; BEGIN
              SELECT id,revision INTO STRICT s,r FROM fulfillment.captain_shifts
                WHERE captain_person_id=7102 AND note='مناوبة التجربة المحلية';
              IF fulfillment.transition_captain_shift('{subjects["captain"]}',s,r,'complete')->>'state'<>'completed'
                THEN RAISE EXCEPTION 'Synthetic shift completion failed'; END IF;
            END $$;""")
            sql(shifts)
            if sql("SELECT state FROM fulfillment.captain_shifts WHERE captain_person_id=7102 AND note='مناوبة التجربة المحلية';") != "completed":
                raise AssertionError("Shift replay overwrote completion")
            print("PASS isolated market creation, replay, price and consent preservation", before)


if __name__ == "__main__":
    main()
