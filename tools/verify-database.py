#!/usr/bin/env python3
"""Verify migrations and restore against a disposable, loopback-only PostgreSQL."""
import os
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import re
import runpy
import secrets
import subprocess
import sys
import tempfile
from threading import Barrier
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "infra/dev"))
from sql_sources import check_definition_ownership, check_function_privileges, check_trigger_ownership, check_write_ownership
from docker_tests import disposable_postgres

MIGRATIONS = ROOT / "backend/database/migrations"
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
FINANCE_TESTS = ROOT / "backend/internal/modules/finance/testdata"


def run(args, **kwargs):
    try:
        return subprocess.run(args, check=True, **kwargs)
    except subprocess.CalledProcessError as error:
        detail = error.stderr or ""
        if isinstance(detail, bytes):
            detail = detail.decode(errors="replace")
        raise RuntimeError(f"{args[0]} failed ({error.returncode}): {detail}") from None


def staff_store_orders_fixture():
    # Exercise the exact sqlc read query for list, detail and direct lookup.
    source = (ROOT / "backend/internal/modules/commerce/internal/queries/query.sql").read_text()
    query = source.split("-- name: ReadStoreOrders :many", 1)[1].split("-- name: TransitionStoreOrder", 1)[0].strip().rstrip(";")
    parameters = {
        "provider_subject": "$1", "store_id": "$2", "order_id": "$3", "page_state": "$4",
        "before_id": "NULL", "include_review": "true", "include_returns": "true",
    }
    query = re.sub(r"sqlc\.(?:n?arg)\((\w+)\)", lambda match: parameters[match[1]], query)
    projection = ("CREATE FUNCTION pg_temp.staff_order_projection(uuid,bigint,bigint,text) RETURNS SETOF jsonb "
                  "LANGUAGE sql VOLATILE AS $projection$ SELECT to_jsonb(r) FROM (" + query +
                  ") r; $projection$;\n")
    return projection + (ROOT / "backend/internal/modules/commerce/testdata/staff_store_orders_verify.sql").read_text()


def main():
    versions = [int(p.name.split("_", 1)[0]) for p in sorted(MIGRATIONS.glob("*.sql"))]
    if not versions or versions != list(range(1, len(versions) + 1)):
        raise SystemExit("Migration versions must be nonempty and contiguous")
    check_function_privileges(MIGRATIONS)
    check_write_ownership(MIGRATIONS)
    check_trigger_ownership(MIGRATIONS)
    check_definition_ownership(MIGRATIONS)

    with tempfile.TemporaryDirectory(prefix="bthwani-db-check-") as temporary:
        executor = str(Path(temporary) / "migrate")
        run(["go", "build", "-mod=readonly", "-o", executor, "."], cwd=ROOT / "tools/locked-migrate")
        password = secrets.token_hex(24)
        with disposable_postgres(IMAGE, password, "db-check") as container:
            def sql(statement, database="stores"):
                return run(["docker", "exec", "-i", container, "psql", "-X", "-qAt",
                            "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", database],
                           input=statement, capture_output=True, text=True).stdout.strip()

            deadline = time.monotonic() + 90
            while True:
                ready = subprocess.run(["docker", "exec", container, "pg_isready", "-h", "127.0.0.1",
                                        "-U", "postgres", "-d", "stores"], capture_output=True)
                if ready.returncode == 0:
                    break
                if time.monotonic() >= deadline:
                    raise RuntimeError("Isolated PostgreSQL did not become ready")
                time.sleep(1)
            port = run(["docker", "port", container, "5432/tcp"], capture_output=True, text=True).stdout.strip()
            if not re.fullmatch(r"127\.0\.0\.1:[0-9]+", port):
                raise RuntimeError("Unexpected PostgreSQL binding")
            sql("CREATE ROLE scope_runtime LOGIN; CREATE ROLE identity_runtime LOGIN; "
                "REVOKE CONNECT ON DATABASE stores FROM PUBLIC; GRANT CONNECT ON DATABASE stores TO scope_runtime;")
            env = {**os.environ, "BTHWANI_MIGRATION_DSN": f"postgres://postgres:{password}@{port}/stores?sslmode=disable"}

            def migrate(target=None, expected=0):
                command = [executor, str(MIGRATIONS), "up"] + ([str(target)] if target else [])
                result = run(command, env=env, capture_output=True, text=True, timeout=110)
                if result.stdout.strip() != f"MIGRATION_APPLIED_COUNT {expected}":
                    raise RuntimeError("Unexpected migration count: " + result.stdout.strip())

            def fingerprint(database="stores"):
                return sql("SELECT count(*) || ':' || md5(coalesce(string_agg(row_to_json(c)::text, ',' ORDER BY id), '')) "
                           "FROM catalog.product_categories c;", database)

            def privileges(database="stores"):
                result = sql("SELECT has_table_privilege('scope_runtime','commerce.order_items','SELECT'), "
                             "has_function_privilege('scope_runtime', "
                             "'commerce.measured_quantity_projection(bigint,bigint)','EXECUTE'), "
                             "has_function_privilege('scope_runtime', "
                             "'finance.read_return_payment_evidence_page(uuid,bigint,bigint,boolean)','EXECUTE'), "
                             "has_table_privilege('scope_runtime','commerce.refund_line_facts','SELECT'), "
                             "to_regprocedure('finance.partial_inspected_wallet_refund_candidate_legacy(bigint,bigint)') IS NULL;", database)
                if result != "f|f|t|f|t":
                    raise RuntimeError("Unexpected runtime privileges: " + result)
                public_routines = sql("""
                    SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                    CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                    WHERE n.nspname NOT IN ('pg_catalog','information_schema','public')
                      AND n.nspname !~ '^pg_' AND a.grantee=0 AND a.privilege_type='EXECUTE'
                      AND NOT EXISTS (SELECT FROM pg_depend d
                          WHERE d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.deptype='e');
                """, database)
                if public_routines != "0":
                    raise RuntimeError("Product routines must not grant EXECUTE to PUBLIC")
                private_access = sql("""
                    SELECT has_function_privilege('scope_runtime','merchants.ensure_store_availability()','EXECUTE'),
                        has_function_privilege('scope_runtime',
                            'catalog.insert_catalogue_offer(uuid,bigint,bigint,uuid,text,bigint,text,integer,boolean)','EXECUTE'),
                        has_function_privilege('scope_runtime',
                            'inventory.apply_stock_receipt(uuid,bigint,bigint,uuid,uuid,integer,text)','EXECUTE');
                """, database)
                if private_access != "f|f|f":
                    raise RuntimeError("Runtime access must go through the owning authorization routines")
                count_access = sql("""
                    SELECT has_function_privilege('scope_runtime',
                        'inventory.count_branch_stock(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer)','EXECUTE'),
                        has_function_privilege('scope_runtime',
                        'inventory.count_central_stock(uuid,bigint,bigint,uuid,uuid,bigint,integer)','EXECUTE'),
                        has_function_privilege('scope_runtime',
                        'inventory.count_stock_lot(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer)','EXECUTE'),
                        has_function_privilege('scope_runtime',
                        'inventory.approve_stock_count(uuid,bigint,bigint,uuid,uuid,uuid,uuid,boolean,bigint,integer,text)','EXECUTE');
                """, database)
                if count_access != "f|f|f|t":
                    raise RuntimeError("Stock counts must go through the approval routines")

            def validate_routines():
                # Function groups can refer to views and routines created later in the
                # stream. Recompile them after installation with body checking enabled.
                # The transaction rolls back all replacements and preserves the schema.
                checked = int(sql("""
                    BEGIN;
                    SET LOCAL check_function_bodies = on;
                    DO $validation$
                    DECLARE routine record; checked integer := 0;
                    BEGIN
                        FOR routine IN
                            SELECT p.oid, n.nspname, p.proname,
                                   pg_get_function_identity_arguments(p.oid) AS arguments
                            FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                            JOIN pg_language l ON l.oid=p.prolang
                            WHERE n.nspname NOT IN ('pg_catalog','information_schema','public')
                              AND n.nspname !~ '^pg_' AND p.prokind='f'
                              AND l.lanname IN ('sql','plpgsql')
                              AND NOT EXISTS (SELECT FROM pg_depend d
                                  WHERE d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.deptype='e')
                            ORDER BY n.nspname,p.proname,p.oid
                        LOOP
                            BEGIN
                                EXECUTE pg_get_functiondef(routine.oid);
                            EXCEPTION WHEN OTHERS THEN
                                RAISE EXCEPTION 'Invalid routine %.%(%) [%] %',
                                    routine.nspname, routine.proname, routine.arguments, SQLSTATE, SQLERRM;
                            END;
                            checked := checked + 1;
                        END LOOP;
                        PERFORM set_config('bthwani.validation_count', checked::text, true);
                    END;
                    $validation$;
                    SELECT current_setting('bthwani.validation_count');
                    ROLLBACK;
                """))
                if checked == 0:
                    raise RuntimeError("No product routines were validated")
                return checked

            # The publication migration must preserve unknown history while
            # recognizing an unchanged, initially hidden Offer as never public.
            migrate(291, expected=291)
            sql("""BEGIN; SET LOCAL session_replication_role=replica;
              INSERT INTO merchants.stores(id,name) VALUES(990000,'Synthetic migration Store');
              INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id,available,revision)
               SELECT n,990000,('00000000-0000-4000-8000-000000'||n)::uuid,'unit',100,'USD',
                ('00000000-0000-4000-8000-000000'||n)::uuid,('00000000-0000-4000-8000-000000'||n)::uuid,false,
                CASE WHEN n=990001 THEN 1 ELSE 2 END FROM generate_series(990001,990002) n;
              INSERT INTO catalog.offer_creation_receipts(offer_id,variant_id,unit,price_minor,currency,stock_qty,available)
               SELECT n,990000,'unit',100,'USD',10,false FROM generate_series(990001,990002) n;
              COMMIT;""")
            migrate(537, expected=537-291)
            # A legacy active gift has no ledger evidence. The real migration
            # must fail atomically before the database can advance to 538.
            sql("""BEGIN; SET LOCAL session_replication_role=replica;
              INSERT INTO identity.people(id) VALUES (990021),(990022);
              INSERT INTO finance.gift_credits
                (id,request_id,payer_person_id,recipient_person_id,recipient_verified,amount_minor,
                 remaining_minor,currency,payer_debited,state) OVERRIDING SYSTEM VALUE
                VALUES (990021,'00000000-0000-4000-8000-000000990021',990021,990022,true,100,100,'YER',true,'active');
              INSERT INTO finance.gift_credit_events
                (gift_credit_id,request_id,event_kind,actor_person_id,amount_minor,remaining_after_minor)
                VALUES (990021,'00000000-0000-4000-8000-000000990021','issued_active',990021,100,100);
              COMMIT;""")
            rejected = subprocess.run([executor, str(MIGRATIONS), "up"], env=env, capture_output=True, text=True, timeout=110)
            if rejected.returncode == 0 or "reconcile before upgrading" not in rejected.stderr:
                raise RuntimeError("Legacy gift migration was not rejected: " + rejected.stderr)
            if sql("SELECT to_regprocedure('finance.assert_gift_credit_ledger_continuity()') IS NULL;") != "t":
                raise RuntimeError("Failed gift migration left its function behind")
            sql("""BEGIN; SET LOCAL session_replication_role=replica;
              DELETE FROM finance.gift_credit_events WHERE gift_credit_id=990021;
              DELETE FROM finance.gift_credits WHERE id=990021;
              DELETE FROM identity.people WHERE id IN (990021,990022); COMMIT;""")
            migrate(539, expected=2)
            sql("""BEGIN; SET LOCAL session_replication_role=replica;
              INSERT INTO identity.people(id) VALUES (990023);
              INSERT INTO identity.identity_links(provider_subject,person_id)
                VALUES ('00000000-0000-4000-8000-000000990023',990023);
              SELECT promotions.earn_loyalty_points(
                '00000000-0000-4000-8000-000000990024','platform',NULL,990023,12,'platform',NULL);
              COMMIT;""")
            gift_checks = runpy.run_path(str(ROOT / "tools/verify-gift-recipient-races.py"))
            def migrate_review_photos():
                migrate(569, expected=569-539)
                # Seed the former Store photo owner before moving its data and receipts.
                fixture = (ROOT / "backend/internal/modules/discovery/testdata/store_review_photos_verify.sql").read_text()
                seed = fixture.split("DO $$", 1)[0].replace(
                    "INSERT INTO discovery.review_photo_subjects(store_review_id) VALUES(944006);\n", "")
                sql(seed + """
                  SELECT discovery.review_photo('00000000-0000-4000-8000-000000944001',944005,'customer','upload',
                    '00000000-0000-4000-8000-000000944099',0,1,decode('ffd8ff000102030405060708090a0b0c','hex'),NULL);
                  COMMIT;""")
                migrate(expected=len(versions)-569)
                replay = sql("""
                  SELECT discovery.review_photo('00000000-0000-4000-8000-000000944001',944005,'customer','upload',
                    '00000000-0000-4000-8000-000000944099',0,1,decode('ffd8ff000102030405060708090a0b0c','hex'),NULL)->>'revision';
                """)
                if replay != "1" or sql("""SELECT count(*) FROM discovery.review_photo_receipts r
                    JOIN discovery.review_photo_subjects s ON s.id=r.subject_id
                    WHERE s.store_review_id=944006 AND r.request_id='00000000-0000-4000-8000-000000944099';""") != "1":
                    raise RuntimeError("Store photo migration lost the original receipt")
                sql("""BEGIN; SET LOCAL session_replication_role=replica;
                  DELETE FROM discovery.review_photo_receipts WHERE subject_id IN
                    (SELECT id FROM discovery.review_photo_subjects WHERE store_review_id=944006);
                  DELETE FROM discovery.review_photos WHERE subject_id IN
                    (SELECT id FROM discovery.review_photo_subjects WHERE store_review_id=944006);
                  DELETE FROM discovery.review_photo_subjects WHERE store_review_id=944006;
                  DELETE FROM discovery.store_reviews WHERE id=944006;
                  DELETE FROM discovery.store_ratings WHERE order_id=944005;
                  DELETE FROM commerce.orders WHERE id=944005;
                  DELETE FROM merchants.stores WHERE id=944004;
                  DELETE FROM operators.operators WHERE person_id=944003;
                  DELETE FROM identity.identity_links WHERE person_id IN (944001,944002,944003);
                  DELETE FROM identity.people WHERE id IN (944001,944002,944003); COMMIT;""")
                print("PASS Store review photo migration preserves authorized receipt replay")

            gift_checks["verify_upgrade"](sql, migrate_review_photos)
            if sql("""SELECT promotions.read_loyalty_account(
                        '00000000-0000-4000-8000-000000990023','platform',NULL,NULL)->>'pointsBalance' = '12'
                        AND EXISTS (SELECT FROM promotions.loyalty_entries
                         WHERE request_id='00000000-0000-4000-8000-000000990024' AND points_delta=12);""") != "t":
                raise RuntimeError("Loyalty activation failed to preserve balance and entry")
            # The internal primitive remains race-safe; runtime access is separately denied.
            redeem = """SELECT promotions.redeem_loyalty_points(
                    '00000000-0000-4000-8000-000000990023','00000000-0000-4000-8000-000000990025',
                    'platform',NULL,990023,3,'platform',NULL);"""
            with ThreadPoolExecutor(max_workers=2) as pool:
                start = Barrier(2, timeout=10)

                def redeem_once():
                    start.wait()
                    return json.loads(sql(redeem))

                outcomes = [pool.submit(redeem_once) for _ in range(2)]
                first, second = [outcome.result() for outcome in outcomes]
            if (first["replayed"] == second["replayed"]
                    or first["entry"] != second["entry"]
                    or first["account"]["pointsBalance"] != 9
                    or second["account"]["pointsBalance"] != 9):
                raise RuntimeError("Concurrent loyalty retries did not return one durable redemption")
            gift_checks["verify"](sql, "stores")
            sql("CREATE DATABASE store_support_race TEMPLATE stores;")
            try:
                runpy.run_path(str(ROOT / "tools/verify-store-support-races.py"))["verify"](sql, "store_support_race")
            finally:
                sql("DROP DATABASE store_support_race;")
            runpy.run_path(str(ROOT / "tools/verify-order-cancellation-races.py"))["verify"](sql, "stores")
            runpy.run_path(str(ROOT / "tools/verify-order-item-removal-races.py"))["verify"](sql, "stores")
            runpy.run_path(str(ROOT / "tools/verify-preparation-note-races.py"))["verify"](sql, "stores")
            runpy.run_path(str(ROOT / "tools/verify-order-gift-races.py"))["verify"](sql, "stores")
            runpy.run_path(str(ROOT / "tools/verify-delivery-threshold-races.py"))["verify"](sql, "stores")
            runpy.run_path(str(ROOT / "tools/verify-delivery-funding-races.py"))["verify"](sql, "stores")
            runpy.run_path(str(ROOT / "tools/verify-store-business-contact-races.py"))["verify"](sql, "stores")
            runpy.run_path(str(ROOT / "tools/verify-store-preparation-estimate-races.py"))["verify"](sql, "stores")
            runpy.run_path(str(ROOT / "tools/verify-store-suspension-races.py"))["verify"](sql, "stores")
            runpy.run_path(str(ROOT / "tools/verify-delivery-tracking-races.py"))["verify"](sql, "stores")
            runpy.run_path(str(ROOT / "tools/verify-order-safety-races.py"))["verify"](sql, "stores")
            if sql("SELECT count(*) FROM catalog.offer_publications WHERE item_id=990001;") != "0" or sql(
                "SELECT first_public_at IS NULL FROM catalog.offer_publications WHERE item_id=990002;") != "t":
                raise RuntimeError("Publication migration misclassified historical Offers")
            sql("""BEGIN; SET LOCAL session_replication_role=replica;
              DELETE FROM catalog.offer_publications WHERE item_id IN (990001,990002);
              DELETE FROM catalog.offer_creation_receipts WHERE offer_id IN (990001,990002);
              DELETE FROM catalog.store_items WHERE id IN (990001,990002);
              DELETE FROM identity.staff_store_epochs WHERE store_id=990000;
              DELETE FROM merchants.stores WHERE id=990000; COMMIT;""")
            checked_routines = validate_routines()
            if not fingerprint().startswith("0:") or sql("SELECT count(*) FROM catalog.product_category_terms;") != "0":
                raise RuntimeError("Product categories must be created by an Operator")
            if sql("SELECT (SELECT count(*) FROM merchants.discovery_categories), "
                   "(SELECT count(*) FROM shopping.sites), (SELECT count(*) FROM shopping.site_revisions);") != "0|0|0":
                raise RuntimeError("Discovery categories and shopping sites must be created by their owners")
            sql((ROOT / "backend/internal/modules/merchants/testdata/discovery_categories_verify.sql").read_text())
            sql((ROOT / "backend/internal/modules/reservations/testdata/reservations_verify.sql").read_text())
            sql((ROOT / "backend/internal/modules/classifieds/testdata/classifieds_verify.sql").read_text())
            sql((ROOT / "backend/internal/modules/accounting/testdata/accounting_verify.sql").read_text())
            sql((ROOT / "backend/internal/modules/content/testdata/banner_placement_verify.sql").read_text())
            sql((ROOT / "backend/internal/modules/content/testdata/discovery_reels_verify.sql").read_text())
            sql((ROOT / "backend/internal/modules/catalog/testdata/product_categories_verify.sql").read_text())
            sql((ROOT / "backend/internal/modules/identity/testdata/store_staff_grants_verify.sql").read_text())
            grant_barrier = Barrier(2)

            def compete_for_staff_invitation(revoke):
                grant_barrier.wait(timeout=15)
                owner = "00000000-0000-4000-8000-000000908001"
                recipient = "00000000-0000-4000-8000-000000908003"
                invitation = "00000000-0000-4000-8000-000000908013"
                command = (f"identity.staff_request('{owner}','revoke',908001,'{invitation}',"
                           "jsonb_build_object('requestId',gen_random_uuid(),'expectedRevision',1))" if revoke else
                           f"identity.staff_request('{recipient}','claim',NULL,NULL,"
                           "jsonb_build_object('requestId',gen_random_uuid(),'tokenHash',repeat('aa',32),"
                           "'expectedRevision',1,'accept',true))")
                return sql("SET ROLE scope_runtime; SELECT CASE WHEN jsonb_typeof(result)='object' "
                           "THEN result->>'status' ELSE result::text END FROM "
                           f"(SELECT {command} AS result) q;")

            with ThreadPoolExecutor(max_workers=2) as pool:
                grants = list(pool.map(compete_for_staff_invitation, (False, True)))
            if "409" not in grants or len(set(grants) & {"accepted", "revoked"}) != 1:
                raise RuntimeError("Concurrent staff invitation decisions did not serialize")
            before = fingerprint()
            sql((FINANCE_TESTS / "return_evidence_seed.sql").read_text())
            snapshots = ("SELECT jsonb_agg(finance.return_evidence_snapshot(id,id) ORDER BY id) "
                         "FROM commerce.orders WHERE id IN (900001,900002);")
            if sql(snapshots) in ("", "null"):
                raise RuntimeError("Return evidence fixture was not readable after installation")
            sql((FINANCE_TESTS / "return_evidence_verify.sql").read_text())
            sql((FINANCE_TESTS / "return_evidence_cleanup.sql").read_text())
            if fingerprint() != before:
                raise RuntimeError("Reference data changed during verification")
            migrate(expected=0)
            sql((ROOT / "backend/internal/modules/fulfillment/testdata/captain_service_fixture.sql").read_text())
            privileges()
            # Isolate captain-pay evidence and competing confirmations from other fixtures.
            sql("CREATE DATABASE captain_pay_check TEMPLATE stores;")
            captain_fixture = (FINANCE_TESTS / "captain_pay_verify.sql").read_text()
            if not captain_fixture.endswith("ROLLBACK;\n"):
                raise RuntimeError("Captain pay fixture must end with rollback")
            # Exercise the same custody and earnings evidence under a choice agreement
            # without replacing the exclusive-tender coverage or retaining fixture data.
            sql("SET bthwani.verify_choice_agreement='on';\n" + captain_fixture, "captain_pay_check")
            sql(captain_fixture.removesuffix("ROLLBACK;\n") + "COMMIT;\n", "captain_pay_check")
            pay_barrier = Barrier(2)

            def confirm_captain_pay(_):
                pay_barrier.wait(timeout=15)
                sql("SELECT finance.confirm_captain_earnings(990106);", "captain_pay_check")

            with ThreadPoolExecutor(max_workers=2) as pool:
                list(pool.map(confirm_captain_pay, range(2)))
            if sql("SELECT count(*) FROM finance.synthetic_captain_earnings WHERE order_id=990106;",
                   "captain_pay_check") != "1" or sql(
                    "SELECT count(*) FROM finance.journal_entries WHERE reference_type='captain_earn' AND reference_id=990106;",
                    "captain_pay_check") != "1":
                raise RuntimeError("Concurrent Captain pay confirmation produced duplicate postings")

            # Keep committed concurrent refund fixtures out of the restore database.
            sql("CREATE DATABASE refund_check TEMPLATE stores;")
            sql((FINANCE_TESTS / "refund_seed.sql").read_text(), "refund_check")
            # Schedule tests enable a platform-wide policy. Keep them isolated
            # from the checkout and refund fixtures.
            sql("CREATE DATABASE geography_check TEMPLATE refund_check;")
            sql((ROOT / "backend/internal/modules/geography/testdata/city_hours_verify.sql").read_text(), "geography_check")
            hours_subject = "00000000-0000-4000-8000-000000000101"
            hours_city = int(sql(f"SET ROLE scope_runtime; SELECT geography.create_city('{hours_subject}',"
                                 "'YE','Synthetic concurrent hours');", "geography_check"))
            hours_barrier = Barrier(2)

            def update_city_hours(opening):
                hours_barrier.wait(timeout=15)
                hours = json.dumps([[{"opensAt": opening, "closesAt": "18:00"}], [], [], [], [], [], []])
                return int(sql(f"SET ROLE scope_runtime; SELECT geography.set_city_operating_hours("
                               f"'{hours_subject}',{hours_city},true,'{hours}'::jsonb,1);", "geography_check"))

            with ThreadPoolExecutor(max_workers=2) as pool:
                hours_results = list(pool.map(update_city_hours, ("08:00", "09:00")))
            if sorted(hours_results) != [-4, 2] or sql(
                    f"SELECT revision FROM geography.public_city_operating_hours WHERE city_id={hours_city};",
                    "geography_check") != "2":
                raise RuntimeError("Concurrent city hours updates did not enforce the revision")
            sql("DROP DATABASE geography_check;")
            sql((ROOT / "backend/internal/modules/shopping/testdata/sites_verify.sql").read_text(), "refund_check")
            # Exercise the runtime role and competing site commands in the isolated database.
            sql("INSERT INTO shopping.site_publishers(person_id) VALUES (900101);", "refund_check")
            site_subject = "00000000-0000-4000-8000-000000000101"
            site_key = "00000000-0000-4000-8000-000000903002"

            def competing_site_commands(commands):
                barrier = Barrier(2)

                def execute(command):
                    barrier.wait(timeout=15)
                    return json.loads(sql("SET ROLE scope_runtime; SELECT " + command + ";", "refund_check"))

                with ThreadPoolExecutor(max_workers=2) as pool:
                    return list(pool.map(execute, commands))

            create_site = (f"shopping.save_site('{site_subject}',0,'{site_key}',NULL,"
                           "'Concurrent site','concurrent-site.example',true)")
            created_sites = competing_site_commands([create_site, create_site])
            if not isinstance(created_sites[0], dict) or created_sites[0] != created_sites[1]:
                raise RuntimeError("Concurrent site creation did not replay the same result")
            site_id = int(created_sites[0]["id"])
            updates = [f"shopping.save_site('{site_subject}',{site_id},NULL,1,'{name}',"
                       "'concurrent-site.example',true)" for name in ("First update", "Second update")]
            updated_sites = competing_site_commands(updates)
            if sum(isinstance(result, dict) and result.get("revision") == "2" for result in updated_sites) != 1 or 409 not in updated_sites:
                raise RuntimeError("Concurrent site updates did not enforce the revision")
            if sql(f"SELECT count(*) FROM shopping.site_revisions WHERE site_id={site_id};", "refund_check") != "2":
                raise RuntimeError("Concurrent site commands created extra revisions")
            sql("UPDATE shopping.site_publishers SET active=false WHERE person_id=900101;", "refund_check")
            sql((FINANCE_TESTS / "payment_readback_verify.sql").read_text(), "refund_check")
            sql((FINANCE_TESTS / "refund_verify.sql").read_text(), "refund_check")
            subject = "00000000-0000-4000-8000-000000000101"
            version = sql(
                "SELECT finance.return_evidence_version(finance.return_evidence_snapshot(900103,900103));",
                "refund_check",
            )
            if not re.fullmatch(r"[a-f0-9]{64}", version):
                raise RuntimeError("Missing concurrent refund evidence")
            attestation = sql(
                f"SELECT finance.attest_return_coupon_evidence('{subject}',900103,900103,'{version}',false)->>'state';",
                "refund_check",
            )
            if attestation != "recorded":
                raise RuntimeError("Concurrent refund attestation failed")
            version = sql(
                f"SELECT finance.read_partial_inspected_wallet_refund('{subject}',900103,900103)->>'evidenceVersion';",
                "refund_check",
            )
            if not re.fullmatch(r"[a-f0-9]{64}", version):
                raise RuntimeError("Missing concurrent refund version")
            barrier = Barrier(2)
            target = 900103

            def refund(request):
                barrier.wait(timeout=15)
                return sql(
                    "SET ROLE scope_runtime; SELECT finance.refund_partial_inspected_wallet_order("
                    f"'{subject}',{target},{target},'{request}','{version}','partial_return_verified');",
                    "refund_check",
                )

            with ThreadPoolExecutor(max_workers=2) as pool:
                results = list(pool.map(refund, [
                    "00000000-0000-4000-8000-000000000204",
                    "00000000-0000-4000-8000-000000000205",
                ]))
            if sum(result == "409" for result in results) != 1 or sum(result.startswith("{") for result in results) != 1:
                raise RuntimeError("Competing refunds did not produce one posting and one conflict")
            if sql("SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_refund' "
                   "AND reference_id=900103;", "refund_check") != "1":
                raise RuntimeError("Competing refunds produced duplicate postings")

            version = sql(
                "SELECT finance.return_evidence_version(finance.return_evidence_snapshot(900104,900104));",
                "refund_check",
            )
            if not re.fullmatch(r"[a-f0-9]{64}", version):
                raise RuntimeError("Missing retry refund evidence")
            if sql(f"SELECT finance.attest_return_coupon_evidence('{subject}',900104,900104,'{version}',false)->>'state';",
                   "refund_check") != "recorded":
                raise RuntimeError("Retry refund attestation failed")
            version = sql(f"SELECT finance.read_partial_inspected_wallet_refund('{subject}',900104,900104)"
                          "->>'evidenceVersion';", "refund_check")
            if not re.fullmatch(r"[a-f0-9]{64}", version):
                raise RuntimeError("Missing retry refund version")
            target = 900104
            with ThreadPoolExecutor(max_workers=2) as pool:
                results = list(pool.map(refund, ["00000000-0000-4000-8000-000000000206"] * 2))
            if results[0] != results[1] or not results[0].startswith("{"):
                raise RuntimeError("Concurrent retries did not return the same refund")
            if sql("SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_refund' "
                   "AND reference_id=900104;", "refund_check") != "1":
                raise RuntimeError("Concurrent retries produced duplicate postings")

            # Exercise coupon locking and explicit financial cancellation release in the isolated database.
            sql((ROOT / "backend/internal/modules/promotions/testdata/coupon_seed.sql").read_text(), "refund_check")
            redeem = """
                CREATE FUNCTION pg_temp.try_redeem(target bigint) RETURNS text LANGUAGE plpgsql AS $$
                BEGIN
                    RETURN commerce.apply_order_coupon(900104,'VERIFY',target)::text;
                EXCEPTION WHEN serialization_failure THEN RETURN 'conflict';
                END $$;
                SELECT pg_temp.try_redeem(%d);
            """

            def redeem_order(order):
                barrier.wait(timeout=15)
                return sql(redeem % order, "refund_check")

            barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                results = list(pool.map(redeem_order, [901001, 901002]))
            if sorted(results) != ["50", "conflict"]:
                raise RuntimeError("Concurrent coupon limit was not enforced")
            winner = 901001 if results[0] == "50" else 901002
            if sql("SELECT redeemed_count FROM promotions.coupons WHERE id=901001;", "refund_check") != "1":
                raise RuntimeError("Coupon redemption count mismatch")
            snapshot = sql(
                "SELECT r.funding_source||':'||r.subtotal_minor||':'||r.discount_minor||':'||"
                "r.final_total_minor||':'||o.total_minor FROM promotions.order_redemptions r "
                f"JOIN commerce.orders o ON o.id=r.order_id WHERE r.order_id={winner};", "refund_check"
            )
            if snapshot != "merchant:400:50:350:350":
                raise RuntimeError("Coupon funding or payable snapshot mismatch")
            sql(f"UPDATE commerce.orders SET status='cancelled' WHERE id={winner};", "refund_check")
            if sql("SELECT redeemed_count FROM promotions.coupons WHERE id=901001;", "refund_check") != "1":
                raise RuntimeError("A raw status change restored coupon funding")
            if sql(f"SELECT promotions.release_order_coupon({winner});", "refund_check") != "t":
                raise RuntimeError("Explicit coupon release failed")
            if sql(f"SELECT promotions.release_order_coupon({winner});", "refund_check") != "f":
                raise RuntimeError("Coupon release was not idempotent")
            if sql("SELECT redeemed_count FROM promotions.coupons WHERE id=901001;", "refund_check") != "0":
                raise RuntimeError("Coupon cancellation did not restore exactly one use")
            sql("UPDATE promotions.coupons SET expires_at=clock_timestamp()-interval '1 second' WHERE id=901001;", "refund_check")
            if sql(redeem % 901003, "refund_check") != "conflict":
                raise RuntimeError("Expired coupon was redeemed")

            sql((ROOT / "backend/internal/modules/commerce/testdata/checkout_saleable_verify.sql").read_text(), "refund_check")
            sql(staff_store_orders_fixture(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/order_cancellation_policy_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/merchants/testdata/store_delivery_threshold_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/merchants/testdata/store_business_contact_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/merchants/testdata/store_preparation_estimate_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/order_cancellation_commands_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/order_item_removal_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/order_cancellation_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/order_item_projection_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/inventory/testdata/order_item_removal_verify.sql").read_text(), "refund_check")
            removal_fixture = (FINANCE_TESTS / "order_item_removal_verify.sql").read_text()
            sql("SET bthwani.verify_choice_agreement='on';\n" + removal_fixture, "refund_check")
            sql(removal_fixture, "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/effective_item_refund_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/promotions/testdata/order_item_removal_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/delivery_reschedule_verify.sql").read_text(), "refund_check")
            gift_fixture = (FINANCE_TESTS / "prepare_gift_recipient.sql").read_text() + "\n"
            sql(gift_fixture + (FINANCE_TESTS / "gift_credits_verify.sql").read_text(), "refund_check")
            sql(gift_fixture + (FINANCE_TESTS / "gift_credit_continuity_verify.sql").read_text(), "refund_check")
            sql((FINANCE_TESTS / "gift_credit_page_verify.sql").read_text(), "refund_check")
            sql((FINANCE_TESTS / "gift_invitation_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/promotions/testdata/loyalty_budget_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/promotions/testdata/loyalty_program_verify.sql").read_text(), "refund_check")
            sql("CREATE DATABASE loyalty_earning_check TEMPLATE stores;")
            try:
                sql((ROOT / "backend/internal/modules/promotions/testdata/loyalty_earning_verify.sql").read_text(), "loyalty_earning_check")
                runpy.run_path(str(ROOT / "tools/verify-loyalty-races.py"))["verify"](sql, container, "loyalty_earning_check")
            finally:
                sql("DROP DATABASE loyalty_earning_check;")
            sql((ROOT / "backend/internal/modules/fulfillment/testdata/external_delivery_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/identity/testdata/support_temp_access_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/identity/testdata/platform_observability_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/platform/observability/testdata/webhook_queue.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/identity/testdata/store_support_access_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/identity/testdata/store_support_request_fencing_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/identity/testdata/store_support_read_history_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/integration_orders_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/developer/testdata/credential_rotation_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/developer/testdata/delivery_leases_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/developer/testdata/creation_requests_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/delivery_tracking_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/order_attention_verify.sql").read_text(), "refund_check")
            attention_fixture = (ROOT / "backend/internal/modules/notifications/testdata/order_attention_verify.sql").read_text()
            sql(attention_fixture, "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/checkout_campaign_source_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/merchants/testdata/store_visibility_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/staff_operational_offers_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/offer_purchase_limit_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/offer_hours_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/offer_complements_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/public_store_offers_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/discovery/testdata/shopping_lists_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/notifications/testdata/android_retry_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/notifications/testdata/offer_alerts_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/notifications/testdata/offer_price_alerts_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/notifications/testdata/store_offer_marketing_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/content/testdata/store_pages_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/store_policy_snapshot_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/manual_acceptance_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/order_store_identity_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/order_catalog_identity_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/order_gift_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/order_on_way_request_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/store_inquiries_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/store_conversations_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/store_inquiry_attachments_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/conversation_visuals_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/notifications/testdata/inquiry_history_verify.sql").read_text(), "refund_check")
            # Independent runtime connections publish the first policy and replay its receipt.
            # The fixture prefix creates only synthetic identities and orders in this clone.
            sql("CREATE DATABASE order_attention_race TEMPLATE refund_check;")
            sql(attention_fixture.split("DO $test$", 1)[0] + "COMMIT;", "order_attention_race")
            attention_operator = "'00000000-0000-4000-8000-000000998704'"
            attention_merchant = "'00000000-0000-4000-8000-000000998702'"

            def attention_race(statements):
                gate = Barrier(len(statements))

                def execute(statement):
                    gate.wait(timeout=15)
                    return sql("SET ROLE scope_runtime; " + statement, "order_attention_race")

                with ThreadPoolExecutor(max_workers=len(statements)) as pool:
                    return list(pool.map(execute, statements))

            publish = (f"SELECT commerce.publish_order_attention_policy({attention_operator},"
                       "'00000000-0000-4000-8000-000000998711',0,60,120,180);")
            published = [json.loads(r) for r in attention_race([publish] * 4)]
            if any(p != published[0] for p in published):
                raise RuntimeError("Concurrent initial attention publication did not replay")
            version = published[0]["version"]
            competing = [
                f"SELECT commerce.publish_order_attention_policy({attention_operator},"
                f"'00000000-0000-4000-8000-00000099871{i}',{version},60,120,180);"
                for i in (2, 3)
            ]
            outcomes = attention_race(competing)
            if outcomes.count("409") != 1 or sum(r.startswith("{") for r in outcomes) != 1:
                raise RuntimeError(f"Concurrent attention policy CAS failed: {outcomes}")

            # Prepare due events using the captured policy, then race worker retries.
            sql(f"""
              INSERT INTO commerce.order_attention(order_id,policy_version,eligible_at,pickup_ready_at,eligibility_generation) VALUES
               (998720,{version},clock_timestamp()-interval '10 minutes',NULL,1),
               (998721,{version},NULL,clock_timestamp()-interval '10 minutes',0);
              INSERT INTO commerce.order_attention_events(order_id,policy_version,kind,due_at)
               VALUES(998721,{version},'pickup_ready',clock_timestamp()-interval '9 minutes');
              SELECT commerce.evaluate_order_attention(998720);
              SELECT commerce.evaluate_order_attention(998721);
            """, "order_attention_race")
            event_ids = sql("SELECT string_agg(id::text,',' ORDER BY id) FROM commerce.order_attention_events "
                            "WHERE order_id IN (998720,998721);", "order_attention_race").split(",")
            if len(event_ids) != 4:
                raise RuntimeError(f"Attention race did not produce four due events: {event_ids}")

            def deliver_attention(event):
                return (f"BEGIN; SELECT notifications.record_order_attention({event}); "
                        f"SELECT support.record_order_attention({event}); "
                        f"SELECT commerce.finish_order_attention_event({event}); COMMIT;")

            for event in event_ids:
                results = attention_race([deliver_attention(event)] * 4)
                if any(r.splitlines()[-1] != "t" for r in results):
                    raise RuntimeError(f"Concurrent attention delivery failed: {results}")
            if sql("SELECT (SELECT count(*) FROM notifications.order_attention_receipts) || '|' || "
                   "(SELECT count(*) FROM support.order_attention_escalations) || '|' || "
                   "(SELECT count(*) FROM commerce.order_attention_events WHERE state='done');",
                   "order_attention_race") != "2|2|4":
                raise RuntimeError("Concurrent attention workers duplicated or lost receipts")

            # A manual acceptance racing delivery must leave no actionable stale
            # reminder. If the worker wins, its receipt remains historical and hidden.
            sql(f"""
              BEGIN; SET LOCAL session_replication_role=replica;
              INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method)
               OVERRIDING SYSTEM VALUE VALUES
               (998722,'00000000-0000-4000-8000-000000998722',998701,998702,'pending','USD',0,'pickup');
              INSERT INTO finance.order_commission_terms(order_id,commission_bps,source) VALUES (998722,0,'preview_default');
              INSERT INTO commerce.order_attention(order_id,policy_version,eligible_at,eligibility_generation)
               VALUES(998722,{version},clock_timestamp()-interval '10 minutes',1);
              COMMIT;
              SELECT commerce.evaluate_order_attention(998722);
            """, "order_attention_race")
            pending_event = int(sql("SELECT id FROM commerce.order_attention_events WHERE order_id=998722 "
                                    "AND kind='store_reminder';", "order_attention_race"))
            accept = f"SELECT commerce.transition_store_order({attention_merchant},998702,998722,1,'accept');"
            delivery, accepted = attention_race([deliver_attention(pending_event), accept])
            if accepted != "2":
                raise RuntimeError(f"Concurrent attention acceptance failed: {delivery}, {accepted}")
            sql("SET ROLE scope_runtime; SELECT commerce.evaluate_order_attention(998722);", "order_attention_race")
            if sql("SELECT count(*) FROM commerce.order_attention_events WHERE order_id=998722 "
                   "AND (state='pending' OR commerce.order_attention_visible(id));", "order_attention_race") != "0":
                raise RuntimeError("Acceptance left a pending or visible attention event")

            # Support resolution and the Store's completion serialize on the order.
            escalation = int(sql("SELECT s.id FROM support.order_attention_escalations s "
                                 "JOIN commerce.order_attention_events e ON e.id=s.event_id "
                                 "WHERE e.kind='pickup_escalation';", "order_attention_race"))
            resolution = (f"SELECT support.resolve_order_attention({attention_operator},{escalation},"
                          "'00000000-0000-4000-8000-000000998714','Reviewed');")
            complete = f"SELECT commerce.transition_store_order({attention_merchant},998702,998721,1,'complete');"
            resolution_result, completion = attention_race([resolution, complete])
            if completion != "2" or not (resolution_result == "409" or
                                         json.loads(resolution_result)["state"] == "resolved"):
                raise RuntimeError(f"Concurrent attention resolution/completion failed: {resolution_result}, {completion}")
            if sql("SELECT count(*) FROM notifications.order_attention_receipts r "
                   "JOIN commerce.order_attention_events e ON e.id=r.event_id "
                   "WHERE e.order_id=998721 AND commerce.order_attention_visible(e.id);",
                   "order_attention_race") != "0":
                raise RuntimeError("Completed pickup retained a visible notification")
            # Race independent transactions on the same inquiry request key.
            sql("CREATE DATABASE inquiry_race TEMPLATE refund_check;")
            sql("""
              BEGIN;
              SET LOCAL session_replication_role=replica;
              INSERT INTO identity.people(id) VALUES (998101),(998102);
              INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
               ('00000000-0000-4000-8000-000000998101',998101),
               ('00000000-0000-4000-8000-000000998102',998102);
              INSERT INTO merchants.merchants(id,person_id,state) VALUES (998102,998102,'active');
              INSERT INTO merchants.stores(id,name) VALUES (998102,'Synthetic inquiry race Store');
              INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (998102,998102);
              INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
               VALUES (998102,'00000000-0000-4000-8000-000000998110','Synthetic inquiry race Store','City','Address','published',now());
              INSERT INTO merchants.store_availability(store_id) VALUES (998102);
              INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (998102,998102);
              COMMIT;
            """, "inquiry_race")
            inquiry_barrier = Barrier(2)

            def compete_inquiry(command):
                inquiry_barrier.wait(timeout=15)
                return sql("SET ROLE scope_runtime; SELECT " + command + "::text;", "inquiry_race")

            inquiry_actor = "'00000000-0000-4000-8000-000000998101',998102,NULL,false"
            inquiry_audio = "'audio/webm',decode('1a45dfa30000000000000000','hex'),NULL"
            inquiry_audio_changed = "'audio/webm',decode('1a45dfa3000000000000000001','hex'),NULL"

            def inquiry_attachment(key, attachment):
                return (f"commerce.send_inquiry_attachment({inquiry_actor},"
                        f"'00000000-0000-4000-8000-000000{key}',{attachment})")

            first_attachment = inquiry_attachment("998121", inquiry_audio)
            with ThreadPoolExecutor(max_workers=2) as pool:
                replayed = list(pool.map(compete_inquiry, (first_attachment, first_attachment)))
            if (replayed[0] != replayed[1] or not replayed[0].startswith("{") or
                    json.loads(replayed[0]).get("audio") is not True or sql(
                    "SELECT count(*) FROM commerce.order_messages WHERE request_id="
                    "'00000000-0000-4000-8000-000000998121';", "inquiry_race") != "1"):
                raise RuntimeError(f"Concurrent inquiry attachment replay failed: {replayed}")

            inquiry_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                changed = list(pool.map(compete_inquiry, (
                    inquiry_attachment("998122", inquiry_audio),
                    inquiry_attachment("998122", inquiry_audio_changed))))
            if changed.count("409") != 1 or sum(r.startswith("{") for r in changed) != 1:
                raise RuntimeError(f"Concurrent inquiry attachment changes did not conflict: {changed}")

            inquiry_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                collision = list(pool.map(compete_inquiry, (
                    inquiry_attachment("998123", inquiry_audio),
                    f"commerce.send_inquiry({inquiry_actor},"
                    "'00000000-0000-4000-8000-000000998123','رسالة صوتية',NULL)")))
            if collision.count("409") != 1 or sum(r.startswith("{") for r in collision) != 1:
                raise RuntimeError(f"Concurrent inquiry text and attachment did not conflict: {collision}")
            if sql("""
              SELECT count(*) FROM commerce.order_messages m
              WHERE m.request_id IN ('00000000-0000-4000-8000-000000998121',
                '00000000-0000-4000-8000-000000998122','00000000-0000-4000-8000-000000998123');
            """, "inquiry_race") != "3":
                raise RuntimeError("Concurrent inquiry sends duplicated messages")
            if sql("""
              SELECT count(*) FROM commerce.order_message_audio a
              JOIN commerce.order_messages m ON m.id=a.message_id
              WHERE m.request_id='00000000-0000-4000-8000-000000998123';
            """, "inquiry_race") != ("1" if json.loads(next(r for r in collision if r != "409")).get("audio") is True else "0"):
                raise RuntimeError("Concurrent inquiry collision produced an orphan attachment")
            sql((ROOT / "backend/internal/modules/merchants/testdata/store_business_links_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/merchants/testdata/operator_store_discovery_location_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/merchants/testdata/private_draft_location_verify.sql").read_text(), "refund_check")
            # Two writers with the same profile revision must not replace each other's private pin.
            sql("CREATE DATABASE location_race TEMPLATE stores;")
            location_fixture = (ROOT / "backend/internal/modules/merchants/testdata/private_draft_location_verify.sql").read_text()
            sql(location_fixture.split("DO $$", 1)[0] + "COMMIT;", "location_race")
            location_store = int(sql("SELECT merchants.create_draft('00000000-0000-4000-8000-000000902010',"
                                     "'00000000-0000-4000-8000-000000902098','Location race');", "location_race"))
            location_barrier = Barrier(2)
            def compete_location(latitude):
                location_barrier.wait()
                return sql("SET ROLE scope_runtime; SELECT merchants.save_draft_location_profile("
                           f"'00000000-0000-4000-8000-000000902010',{location_store},1,'Location race',"
                           f"'City','Street',902010,'draft',{latitude},44.2,false);", "location_race")
            with ThreadPoolExecutor(max_workers=2) as pool:
                location_results = list(pool.map(compete_location, (15.3, 15.4)))
            if sorted(location_results) != ["-1", "2"]:
                raise RuntimeError(f"Concurrent draft location writes did not conflict: {location_results}")
            # The visual journal shares idempotency keys with all other message kinds.
            # Exercise independent transactions for both order and inquiry scopes.
            sql("""
              BEGIN;
              SET LOCAL session_replication_role=replica;
              INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
               OVERRIDING SYSTEM VALUE VALUES
               (998420,'00000000-0000-4000-8000-000000998420',998101,998102,'pending','USD',100);
              COMMIT;
            """, "inquiry_race")
            visual_jpeg = "'image/jpeg',decode('ffd8ff00000000000000ffd9','hex')"
            visual_png = "'image/png',decode('89504e470d0a1a0a0000000049454e44ae426082','hex')"

            def visual_command(scope, key, media):
                request = f"'00000000-0000-4000-8000-000000{key}'"
                digest = f"sha256({media.split(',', 1)[1]})"
                if scope == "order":
                    return (f"commerce.send_order_visual('00000000-0000-4000-8000-000000998101',"
                            f"998420,NULL,{request},{media},{digest})")
                return f"commerce.send_inquiry_visual({inquiry_actor},{request},{media},{digest},NULL)"

            for scope, replay_key, conflict_key in (("order", "998431", "998432"),
                                                     ("inquiry", "998433", "998434")):
                inquiry_barrier = Barrier(2)
                command = visual_command(scope, replay_key, visual_jpeg)
                with ThreadPoolExecutor(max_workers=2) as pool:
                    replay = list(pool.map(compete_inquiry, (command, command)))
                if replay[0] != replay[1] or not replay[0].startswith("{") or json.loads(replay[0]).get("image") is not True:
                    raise RuntimeError(f"Concurrent {scope} visual replay failed: {replay}")
                inquiry_barrier = Barrier(2)
                with ThreadPoolExecutor(max_workers=2) as pool:
                    conflict = list(pool.map(compete_inquiry, (
                        visual_command(scope, conflict_key, visual_jpeg),
                        visual_command(scope, conflict_key, visual_png))))
                if conflict.count("409") != 1 or sum(r.startswith("{") for r in conflict) != 1:
                    raise RuntimeError(f"Concurrent {scope} visual media conflict failed: {conflict}")
                if sql(f"""
                  SELECT count(*),count(v.message_id) FROM commerce.order_messages m
                  LEFT JOIN commerce.order_message_visuals v ON v.message_id=m.id
                  WHERE m.request_id IN ('00000000-0000-4000-8000-000000{replay_key}',
                    '00000000-0000-4000-8000-000000{conflict_key}');
                """, "inquiry_race") != "2|2":
                    raise RuntimeError(f"Concurrent {scope} visuals duplicated messages or lost content")

            basket_fixture = (ROOT / "backend/internal/modules/notifications/testdata/basket_reminders_verify.sql").read_text()
            sql(basket_fixture, "refund_check")
            # Isolate committed fixture setup and race independent transactions.
            sql("CREATE DATABASE basket_reminder_race TEMPLATE refund_check;")
            sql(basket_fixture.split("DO $test$", 1)[0] + "COMMIT;", "basket_reminder_race")
            basket_subject = "'00000000-0000-4000-8000-000000998501'"
            basket_key = "'00000000-0000-4000-8000-000000998511'"
            basket_items = """'[{"storeId":998502,"itemId":998508,"quantity":2}]'::jsonb"""

            def compete_basket(statements):
                gate = Barrier(len(statements))

                def execute(statement):
                    gate.wait(timeout=15)
                    return sql("SET ROLE scope_runtime; SELECT " + statement + "::text;", "basket_reminder_race")

                with ThreadPoolExecutor(max_workers=len(statements)) as pool:
                    return list(pool.map(execute, statements))

            create = f"notifications.set_basket_reminder({basket_subject},{basket_key},true,{basket_items})"
            replays = [json.loads(r) for r in compete_basket([create] * 8)]
            reminder = replays[0]["id"]
            if any(r != replays[0] for r in replays) or sql(
                "SELECT count(*) FROM notifications.basket_reminders WHERE customer_id=998501 AND state='pending';",
                "basket_reminder_race"
            ) != "1":
                raise RuntimeError("Concurrent basket reminder creation did not replay")
            other = f"notifications.set_basket_reminder({basket_subject},gen_random_uuid(),true,{basket_items})"
            if any(r != "409" for r in compete_basket([other] * 8)):
                raise RuntimeError("Concurrent basket reminder accepted a second pending consent")
            sql(f"UPDATE notifications.basket_reminders SET created_at=created_at-interval '2 days',"
                f"due_at=due_at-interval '2 days' WHERE id={reminder};", "basket_reminder_race")
            cancel = f"notifications.cancel_basket_reminder({basket_subject},{reminder})"
            reconcile = f"notifications.reconcile_basket_reminder({basket_subject},{reminder},{basket_items})"
            terminal = [json.loads(r) for r in compete_basket([cancel, reconcile] * 4)]
            if (len({r["state"] for r in terminal}) != 1 or terminal[0]["state"] not in ("cancelled", "delivered")
                    or sql(f"SELECT count(*) FROM notifications.basket_reminders WHERE id={reminder} "
                           "AND state IN ('cancelled','delivered');", "basket_reminder_race") != "1"):
                raise RuntimeError("Concurrent basket reminder cancellation and delivery diverged")
            new_keys = compete_basket([other] * 8)
            if new_keys.count("409") != 7 or sum(r.startswith("{") for r in new_keys) != 1:
                raise RuntimeError("Concurrent distinct basket reminder consents did not enforce one pending")
            sql("DROP DATABASE basket_reminder_race;")

            sql("CREATE DATABASE business_links_race TEMPLATE refund_check;")
            try:
                fixture = (ROOT / "backend/internal/modules/merchants/testdata/store_business_links_verify.sql").read_text()
                sql(fixture.split("DO $$", 1)[0] + "COMMIT;", "business_links_race")
                link_barrier = Barrier(2)
                link_keys = [str(uuid.uuid4()), str(uuid.uuid4())]

                def race_link(index):
                    link_barrier.wait()
                    return sql(f"""SELECT merchants.change_store_business_link(
                      '00000000-0000-4000-8000-000000902002',902002,{902004 + index},
                      'link',0,'{link_keys[index]}');""", "business_links_race")

                with ThreadPoolExecutor(max_workers=2) as pool:
                    results = list(pool.map(race_link, range(2)))
                if sorted(results) != ["-1", "1"]:
                    raise RuntimeError(f"Concurrent Store links were not fenced: {results}")
                winner = results.index("1")
                if sql(f"""SELECT merchants.change_store_business_link(
                  '00000000-0000-4000-8000-000000902002',902002,{902004 + winner},
                  'link',0,'{link_keys[winner]}');""", "business_links_race") != "1":
                    raise RuntimeError("Concurrent Store link replay did not recover its receipt")
                with ThreadPoolExecutor(max_workers=2) as pool:
                    revoke = pool.submit(sql, """BEGIN;
                      UPDATE identity.store_access_grants SET revoked_at=clock_timestamp()
                        WHERE person_id=902002 AND store_id=902002;
                      SELECT pg_advisory_xact_lock(981021); SELECT pg_sleep(1); COMMIT;
                    """, "business_links_race")
                    deadline = time.monotonic() + 10
                    while sql("SELECT pg_try_advisory_xact_lock(981021);", "business_links_race") != "f":
                        if revoke.done() or time.monotonic() > deadline:
                            raise RuntimeError("Could not coordinate Store link grant revocation")
                        time.sleep(0.02)
                    replay = pool.submit(sql, f"""SELECT merchants.change_store_business_link(
                      '00000000-0000-4000-8000-000000902002',902002,{902004 + winner},
                      'link',0,'{link_keys[winner]}');""", "business_links_race")
                    revoke.result()
                    if replay.result() != "-4":
                        raise RuntimeError("Revoked Store grant could read a link receipt")
            finally:
                sql("DROP DATABASE business_links_race;")
            sql("CREATE DATABASE manual_acceptance_check TEMPLATE refund_check;")
            try:
                sql("""
                  INSERT INTO identity.identity_links(provider_subject,person_id)
                    VALUES('00000000-0000-4000-8000-000000902002',902002);
                  INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
                """, "manual_acceptance_check")
                manual_order = int(sql("""SELECT commerce.create_order_with_tender(
                  '00000000-0000-4000-8000-000000902001',902002,'00000000-0000-4000-8000-000000981020',
                  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
                """, "manual_acceptance_check"))
                if manual_order <= 0:
                    raise RuntimeError("Could not prepare manual acceptance concurrency fixture")
                with ThreadPoolExecutor(max_workers=2) as pool:
                    revoke = pool.submit(sql, """BEGIN;
                      UPDATE identity.store_access_grants SET revoked_at=clock_timestamp()
                        WHERE person_id=902002 AND store_id=902002;
                      SELECT pg_advisory_xact_lock(981020); SELECT pg_sleep(1); COMMIT;
                    """, "manual_acceptance_check")
                    deadline = time.monotonic() + 10
                    while sql("SELECT pg_try_advisory_xact_lock(981020);", "manual_acceptance_check") != "f":
                        if revoke.done() or time.monotonic() > deadline:
                            raise RuntimeError("Could not coordinate Store grant revocation")
                        time.sleep(0.02)
                    accept = pool.submit(sql, f"""SELECT commerce.transition_store_order(
                      '00000000-0000-4000-8000-000000902002',902002,{manual_order},1,'accept');
                    """, "manual_acceptance_check")
                    revoke.result()
                    if accept.result() != "0":
                        raise RuntimeError("Concurrent revoked Store grant authorized acceptance")
                if sql(f"SELECT status FROM commerce.orders WHERE id={manual_order};", "manual_acceptance_check") != "pending":
                    raise RuntimeError("Revoked Store changed an order")
            finally:
                sql("DROP DATABASE manual_acceptance_check;")
            sql((ROOT / "backend/internal/modules/support/testdata/order_cases_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/support/testdata/product_reports_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/offer_allergens_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/offer_preparation_note_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/order_preparation_note_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/barcode_labels_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/inventory/testdata/reorder_alerts_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/notifications/testdata/lot_expiry_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/inventory/testdata/unsafe_lot_stops_verify.sql").read_text(), "refund_check")
            sql("CREATE DATABASE unsafe_lot_race TEMPLATE refund_check;")
            try:
                setup = (ROOT / "backend/internal/modules/inventory/testdata/unsafe_lot_stops_verify.sql").read_text()
                sql(setup.split("DO $$", 1)[0] + "COMMIT;", "unsafe_lot_race")
                with ThreadPoolExecutor(max_workers=2) as pool:
                    stop = pool.submit(sql, """BEGIN;
                      SELECT inventory.stop_unsafe_lot('00000000-0000-4000-8000-000000902002',902002,902002,
                       '00000000-0000-4000-8000-000000994004','00000000-0000-4000-8000-000000994001','Unsafe');
                      SELECT pg_advisory_xact_lock(994004); SELECT pg_sleep(1); COMMIT;
                    """, "unsafe_lot_race")
                    deadline = time.monotonic() + 10
                    while sql("SELECT pg_try_advisory_xact_lock(994004);", "unsafe_lot_race") != "f":
                        if stop.done() or time.monotonic() > deadline:
                            raise RuntimeError("Could not coordinate unsafe lot stop")
                        time.sleep(0.02)
                    guard = pool.submit(sql, """DO $$ BEGIN
                      BEGIN
                       PERFORM inventory.guard_unsafe_order_lots(994001);
                       RAISE EXCEPTION 'Concurrent unsafe pickup was allowed';
                      EXCEPTION WHEN serialization_failure THEN NULL; END;
                      BEGIN
                       PERFORM 1 FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006' FOR UPDATE;
                       PERFORM inventory.take_stock_lots('00000000-0000-4000-8000-000000902006',7,6,false);
                       RAISE EXCEPTION 'Concurrent unsafe allocation was allowed';
                      EXCEPTION WHEN serialization_failure THEN NULL; END;
                    END $$;""", "unsafe_lot_race")
                    stop.result()
                    guard.result()
                print("PASS concurrent unsafe lot stop and held-order guard")
            finally:
                sql("DROP DATABASE unsafe_lot_race;")
            sql((ROOT / "backend/internal/modules/inventory/testdata/confirmed_transfer_advice_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/inventory/testdata/shipment_discrepancies_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/promotions/testdata/campaign_budget_cap_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/public_discount_checkout_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/first_order_discount_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/promotions/testdata/synthetic_prize_wheel_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/promotions/testdata/synthetic_delivery_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/synthetic_delivery_funding_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/policy_ownership_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/promotions/testdata/customer_bound_coupon_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/promotions/testdata/quantity_offer_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/measured_public_discount_verify.sql").read_text(), "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-public-discount-races.py"))["verify"](sql, "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-first-order-races.py"))["verify"](sql, "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-prize-wheel-races.py"))["verify"](sql, "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-delivery-subscription-races.py"))["verify"](sql, "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-synthetic-delivery-funding-races.py"))["verify"](sql, "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-bound-coupon-races.py"))["verify"](sql, "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/accounting_periods_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/demand_heatmap_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/fulfillment/testdata/peak_multi_assignment_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/geography/testdata/service_area_geofences_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/customer_tender_choice_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/provider_reconciliation_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/cod_discrepancy_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/discovery/testdata/store_review_revisions_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/discovery/testdata/store_rating_edit_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/discovery/testdata/product_ratings_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/discovery/testdata/store_review_photos_verify.sql").read_text(), "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-product-rating-races.py"))["verify"](sql, "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-delivery-rating-races.py"))["verify"](sql, "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-review-photo-races.py"))["verify"](sql, "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-product-photo-races.py"))["verify"](sql, "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/draft_orders_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/subscription_entitlements_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/store_subscription_billing_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/fulfillment/testdata/captain_location_freshness_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/fulfillment/testdata/vehicle_registry_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/fulfillment/testdata/captain_shifts_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/fulfillment/testdata/dispatch_radius_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/mobility/testdata/ride_fare_estimate_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/mobility/testdata/ride_fees_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/mobility/testdata/ride_submission_verify.sql").read_text(), "refund_check")

            # A lost response can cause two independent submissions of the same ride.
            ride_barrier = Barrier(2)
            def compete_ride(_i):
                ride_barrier.wait(timeout=15)
                return json.loads(sql(
                    "SET ROLE scope_runtime; SELECT mobility.request_ride('00000000-0000-4000-8000-000000916002', 916011, 'A', 916011, 'B', 'economy', '00000000-0000-4000-8000-000000916004', NULL, NULL, NULL, NULL, NULL, NULL)::text;",
                    "refund_check",
                ))
            with ThreadPoolExecutor(max_workers=2) as pool:
                ride_results = list(pool.map(compete_ride, [1, 2]))
            ride_count = sql("SELECT count(*) FROM mobility.rides WHERE customer_person_id = 916002 AND request_id = '00000000-0000-4000-8000-000000916004';", "refund_check")
            if ride_results[0] != ride_results[1] or ride_count != "1":
                raise RuntimeError("Concurrent ride submission did not resolve to one ride")
            sql((ROOT / "backend/internal/modules/mobility/testdata/passenger_tracking_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/mobility/testdata/ride_destination_verify.sql").read_text(), "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-ride-destination-races.py"))["verify"](sql, "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-passenger-tracking-races.py"))["verify"](sql, "refund_check")
            sql((ROOT / "backend/internal/modules/support/testdata/passenger_ride_case_verify.sql").read_text(), "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-passenger-ride-case-races.py"))["verify"](sql, "refund_check")
            sql((ROOT / "backend/internal/modules/support/testdata/captain_ride_safety_verify.sql").read_text(), "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-captain-ride-safety-races.py"))["verify"](sql, "refund_check")
            sql((ROOT / "backend/internal/modules/fulfillment/testdata/captain_shift_assignment_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/fulfillment/testdata/captain_service_verify.sql").read_text(), "refund_check")

            # Competing retries must produce one balanced tip, including across connections.
            sql("CREATE DATABASE tip_check TEMPLATE refund_check;")
            sql((ROOT / "backend/internal/modules/finance/testdata/captain_tip_fixture.sql").read_text(), "tip_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/captain_tip_verify.sql").read_text(), "tip_check")
            tip_barrier = Barrier(2)
            def compete_tip(_index):
                tip_barrier.wait(timeout=15)
                return json.loads(sql(
                    "SET ROLE scope_runtime; SELECT finance.give_captain_tip("
                    "'00000000-0000-4000-8000-000000918001','ride',918011,"
                    "'00000000-0000-4000-8000-000000918023',300,'YER')::text;", "tip_check"))
            with ThreadPoolExecutor(max_workers=2) as pool:
                tip_results = list(pool.map(compete_tip, [1, 2]))
            if tip_results[0] != tip_results[1] or sql(
                "SELECT count(*) FROM finance.captain_tips WHERE ride_id=918011;", "tip_check") != "1":
                raise RuntimeError("Concurrent Captain tip was duplicated")

            # Independent connections race to expand the same delivery search ring.
            sql("CREATE DATABASE ring_check TEMPLATE refund_check;")
            sql(
                "INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (909551), (909555) ON CONFLICT (id) DO NOTHING;"
                "INSERT INTO identity.identity_links(provider_subject, person_id) VALUES ('00000000-0000-4000-8000-000000909551', 909551) ON CONFLICT (provider_subject) DO NOTHING;"
                "INSERT INTO operators.operators(id, person_id, state) OVERRIDING SYSTEM VALUE VALUES (909551, 909551, 'active') ON CONFLICT (id) DO NOTHING;"
                "INSERT INTO geography.cities(id, country_code, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES (909559, 'YE', 'Sanaa', true, 1, 909551) ON CONFLICT (id) DO NOTHING;"
                "INSERT INTO geography.service_areas(id, city_id, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES (909559, 909559, 'Sabeen', true, 1, 909551) ON CONFLICT (id) DO NOTHING;"
                "SET session_replication_role = replica;"
                "INSERT INTO commerce.orders(id, request_id, customer_person_id, store_id, status, currency, total_minor, revision, handover_method, delivery_source, delivery_service_area_id, delivery_city_name, delivery_service_area_name, delivery_address, recipient_name) OVERRIDING SYSTEM VALUE VALUES (909559, '00000000-0000-4000-8000-000000909559', 909555, 902002, 'ready', 'YER', 1000, 1, 'delivery', 'bthwani', 909559, 'Sanaa', 'Sabeen', 'Ring Addr', 'Cust') ON CONFLICT (id) DO NOTHING;"
                "INSERT INTO fulfillment.deliveries(order_id, stage, offer_expires_at, assignment_fenced) VALUES (909559, 'offered', clock_timestamp() + interval '30 minutes', true) ON CONFLICT (order_id) DO UPDATE SET stage='offered', captain_id=NULL, offer_expires_at=clock_timestamp() + interval '30 minutes', assignment_fenced=true, handoff_code=NULL, target_captain_id=NULL;"
                "SET session_replication_role = origin;",
                "ring_check",
            )
            ring_barrier = Barrier(2)
            def compete_ring(_i):
                ring_barrier.wait(timeout=15)
                return json.loads(sql(
                    "SELECT fulfillment.expand_dispatch_radius('00000000-0000-4000-8000-000000909551', 909559, 15.3694, 44.1910, 2000, 1500, 10000)::text;",
                    "ring_check",
                ))
            with ThreadPoolExecutor(max_workers=2) as pool:
                ring_results = list(pool.map(compete_ring, [1, 2]))
            steps = sorted(r["expansionStep"] for r in ring_results)
            if steps != [0, 1]:
                raise RuntimeError(f"Expected monotonic radius expansion steps [0, 1]: {ring_results}")

            # Independent connections race to schedule overlapping shifts for the same Captain.
            sql("CREATE DATABASE shift_check TEMPLATE refund_check;")
            sql(
                "INSERT INTO identity.people(id) VALUES (909661), (909662) ON CONFLICT (id) DO NOTHING;"
                "INSERT INTO identity.identity_links(provider_subject, person_id) VALUES ('00000000-0000-4000-8000-000000909661', 909661), ('00000000-0000-4000-8000-000000909662', 909662) ON CONFLICT (provider_subject) DO NOTHING;"
                "INSERT INTO operators.operators(id, person_id, state) VALUES (909661, 909661, 'active') ON CONFLICT (id) DO NOTHING;"
                "INSERT INTO fulfillment.captains(person_id, active, availability_revision) VALUES (909662, true, 1) ON CONFLICT (person_id) DO UPDATE SET active = true;",
                "shift_check",
            )
            shift_barrier = Barrier(2)
            def compete_shift(note):
                shift_barrier.wait(timeout=15)
                return sql(
                    f"SELECT fulfillment.schedule_captain_shift('00000000-0000-4000-8000-000000909661', 909662, '2026-12-29T08:00:00Z', '2026-12-29T16:00:00Z', '{note}')::text;",
                    "shift_check",
                )
            with ThreadPoolExecutor(max_workers=2) as pool:
                shift_results = list(pool.map(compete_shift, ["Race shift A", "Race shift B"]))
            if sum(1 for r in shift_results if r == "409") != 1 or sum(1 for r in shift_results if r.startswith("{")) != 1:
                raise RuntimeError(f"Expected exactly one scheduled shift and one 409 conflict: {shift_results}")

            # Independent connections race to evaluate stale Captains concurrently.
            sql("CREATE DATABASE stale_cap_check TEMPLATE refund_check;")
            sql(
                "INSERT INTO identity.people(id) VALUES (909771), (909772) ON CONFLICT (id) DO NOTHING;"
                "INSERT INTO identity.identity_links(provider_subject, person_id) VALUES ('00000000-0000-4000-8000-000000909771', 909771), ('00000000-0000-4000-8000-000000909772', 909772) ON CONFLICT (provider_subject) DO NOTHING;"
                "INSERT INTO operators.operators(id, person_id, state) VALUES (909771, 909771, 'active') ON CONFLICT (id) DO NOTHING;"
                "INSERT INTO fulfillment.captains(person_id, active, available_until, availability_revision) VALUES (909772, true, clock_timestamp() + interval '2 hours', 1) ON CONFLICT (person_id) DO UPDATE SET active = true, available_until = clock_timestamp() + interval '2 hours', stale_location_excluded = false, last_heartbeat_at = NULL;",
                "stale_cap_check",
            )
            stale_barrier = Barrier(2)
            def compete_stale(_idx):
                stale_barrier.wait(timeout=15)
                return json.loads(sql(
                    "SELECT fulfillment.evaluate_stale_captains('00000000-0000-4000-8000-000000909771', 15)::text;",
                    "stale_cap_check",
                ))
            with ThreadPoolExecutor(max_workers=2) as pool:
                stale_results = list(pool.map(compete_stale, [1, 2]))
            if sum(r["newlyExcludedCount"] for r in stale_results) != 1 or any(r["totalExcludedCount"] != 1 for r in stale_results):
                raise RuntimeError(f"Expected exactly one newly excluded captain across concurrent evaluations: {stale_results}")

            # Independent connections race to mark the same subscription invoice past_due.
            sql("CREATE DATABASE sub_check TEMPLATE refund_check;")
            sub_created = json.loads(sql(
                "INSERT INTO identity.people(id) VALUES (909881) ON CONFLICT (id) DO NOTHING;"
                "INSERT INTO identity.identity_links(provider_subject, person_id) VALUES ('00000000-0000-4000-8000-000000909881', 909881) ON CONFLICT (provider_subject) DO NOTHING;"
                "INSERT INTO operators.operators(id, person_id, state) VALUES (909881, 909881, 'active') ON CONFLICT (id) DO NOTHING;"
                "SELECT finance.create_service_subscription('00000000-0000-4000-8000-000000909881', gen_random_uuid(), 'store', 902002, 'race_plan', 'باقة سباق', 'YER', 100000, 7)::text;",
                "sub_check",
            ))
            create_sub_barrier = Barrier(2)
            def retry_subscription_creation(_):
                create_sub_barrier.wait(timeout=15)
                return json.loads(sql(
                    "SET ROLE scope_runtime; SELECT finance.create_service_subscription("
                    "'00000000-0000-4000-8000-000000909881','20000000-0000-4000-8000-000000909881',"
                    "'store',902002,'retry_plan','باقة إعادة المحاولة','YER',100000,7)::text;", "sub_check"
                ))
            with ThreadPoolExecutor(max_workers=2) as pool:
                created_subs = list(pool.map(retry_subscription_creation, (1, 2)))
            if created_subs[0]["id"] != created_subs[1]["id"] or sql(
                f"SELECT count(*) FROM finance.subscription_invoices WHERE subscription_id={created_subs[0]['id']};", "sub_check"
            ) != "1":
                raise RuntimeError("Concurrent subscription creation produced duplicate records")
            sub_inv_id = sub_created["invoices"][0]["id"]
            sub_barrier = Barrier(2)
            def compete_sub_past_due(reason):
                sub_barrier.wait(timeout=15)
                return sql(
                    f"SELECT finance.mark_subscription_invoice_past_due('00000000-0000-4000-8000-000000909881', {sub_inv_id}, '{reason}')::text;",
                    "sub_check",
                )
            with ThreadPoolExecutor(max_workers=2) as pool:
                sub_results = list(pool.map(compete_sub_past_due, ["Race reason A", "Race reason B"]))
            if sum(1 for r in sub_results if r == "409") != 1 or sum(1 for r in sub_results if r.startswith("{")) != 1:
                raise RuntimeError(f"Expected exactly one past_due success and one 409 conflict: {sub_results}")

            # Independent connections race to confirm the same open draft order.
            sql("CREATE DATABASE draft_check TEMPLATE refund_check;")
            draft_created = json.loads(sql(
                "INSERT INTO identity.identity_links(provider_subject, person_id) VALUES ('00000000-0000-4000-8000-000000902002', 902002);"
                "INSERT INTO identity.store_access_grants(person_id, store_id) VALUES (902002, 902002);"
                "SELECT commerce.create_store_draft_order('00000000-0000-4000-8000-000000902002', 902002, ARRAY[902002::bigint], ARRAY[1], 'Race draft', 24)::text;",
                "draft_check",
            ))
            draft_tok = draft_created["reviewToken"]
            reviewed_key = "00000000-0000-4000-8000-000000916901"
            reviewed = {
                "requestId": reviewed_key, "draftToken": draft_tok, "storeId": 902002,
                "items": [{"itemId": 902002, "quantity": 1, "expected": {
                    "title": draft_created["items"][0]["title"], "unit": draft_created["items"][0]["unit"], "currency": draft_created["currency"],
                    "priceMinor": draft_created["items"][0]["unitPriceMinor"],
                }}],
                "expectedTotalMinor": draft_created["subtotalMinor"], "handoverMethod": "pickup",
            }
            reviewed_json = json.dumps(reviewed).replace("'", "''")
            sql("""CREATE FUNCTION public.test_reviewed_draft(body jsonb) RETURNS bigint
            LANGUAGE plpgsql AS $test$
            DECLARE
              actor uuid := '00000000-0000-4000-8000-000000902001';
              token uuid := (body->>'draftToken')::uuid;
              req uuid := (body->>'requestId')::uuid;
              order_id bigint;
            BEGIN
              IF commerce.save_checkout_attempt(actor, req, body) <> 1 THEN RETURN -1; END IF;
              IF commerce.bind_reviewed_draft(actor, token, req, body, NULL) <> 1 THEN RETURN -2; END IF;
              order_id := commerce.create_order_with_tender(actor, 902002, req, ARRAY[902002::bigint], ARRAY[1],
                'pickup', NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'wallet', false);
              IF order_id IS NULL OR order_id <= 0 THEN RETURN -3; END IF;
              IF commerce.bind_reviewed_draft(actor, token, req, body, order_id) <> 1 THEN RETURN -4; END IF;
              RETURN order_id;
            END $test$;""", "draft_check")
            def compete_draft(_):
                draft_barrier.wait(timeout=15)
                return sql(f"SELECT public.test_reviewed_draft('{reviewed_json}'::jsonb);", "draft_check")
            draft_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                draft_results = list(pool.map(compete_draft, [1, 2]))
            if draft_results[0] != draft_results[1] or int(draft_results[0]) <= 0:
                raise RuntimeError(f"Concurrent reviewed draft replay failed: {draft_results}")
            sql("DROP DATABASE draft_check;")

            # Independent connections race the same scheduled daily provider reconciliation run.
            sql("CREATE DATABASE recon_check TEMPLATE refund_check;")
            def compete_recon(_):
                recon_barrier.wait(timeout=15)
                return sql(
                    "SELECT finance.run_provider_reconciliation(NULL, '2026-12-28', 'all', 'scheduled_daily')::text;",
                    "recon_check",
                )
            recon_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                recon_results = [json.loads(r) for r in pool.map(compete_recon, [1, 2])]
            if recon_results[0]["id"] != recon_results[1]["id"]:
                raise RuntimeError(f"Concurrent scheduled reconciliation created duplicate runs: {recon_results}")
            recon_count = sql("SELECT count(*) FROM finance.provider_reconciliation_runs WHERE run_date = '2026-12-28' AND provider = 'all' AND trigger_kind = 'scheduled_daily';", "recon_check")
            if recon_count != "1":
                raise RuntimeError(f"Expected 1 scheduled run row, got {recon_count}")
            sql("DROP DATABASE recon_check;")

            # Independent connections race to update the same geofence from revision 1.
            sql("CREATE DATABASE geofence_check TEMPLATE refund_check;")
            sql(
                "INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (914001);"
                "INSERT INTO identity.identity_links(provider_subject, person_id) VALUES ('00000000-0000-4000-8000-000000914001', 914001);"
                "INSERT INTO operators.operators(id, person_id, state) OVERRIDING SYSTEM VALUE VALUES (914001, 914001, 'active');"
                "INSERT INTO geography.cities(id, country_code, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES (914010, 'YE', 'RaceCity', true, 1, 914001);"
                "INSERT INTO geography.service_areas(id, city_id, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES (914011, 914010, 'RaceArea', true, 1, 914001);"
                "SELECT geography.set_service_area_geofence('00000000-0000-4000-8000-000000914001', 914011, 'circle', 15.35, 44.20, 2000, NULL, 500, 'YER', NULL);",
                "geofence_check",
            )
            def compete_geofence(fee):
                gf_barrier.wait(timeout=15)
                return sql(
                    f"SELECT geography.set_service_area_geofence('00000000-0000-4000-8000-000000914001', 914011, 'circle', 15.35, 44.20, 2000, NULL, {fee}, 'YER', 1);",
                    "geofence_check",
                )
            gf_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                gf_results = list(pool.map(compete_geofence, [600, 700]))
            if sum(1 for r in gf_results if r == "409") != 1 or sum(1 for r in gf_results if r.startswith("{")) != 1:
                raise RuntimeError(f"Concurrent geofence race failed: {gf_results}")
            sql("DROP DATABASE geofence_check;")

            # Independent connections race for the 3rd and final peak dispatch slot on one Captain.
            sql("CREATE DATABASE peak_dispatch_check TEMPLATE refund_check;")
            sql(
                "INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (912001), (912002), (912003), (912004);"
                "INSERT INTO identity.identity_links(provider_subject, person_id) VALUES"
                " ('00000000-0000-4000-8000-000000912001', 912001),"
                " ('00000000-0000-4000-8000-000000912002', 912002),"
                " ('00000000-0000-4000-8000-000000912003', 912003),"
                " ('00000000-0000-4000-8000-000000912004', 912004);"
                "INSERT INTO operators.operators(id, person_id, state) OVERRIDING SYSTEM VALUE VALUES (912001, 912001, 'active');"
                "INSERT INTO merchants.merchants(id, person_id, state) OVERRIDING SYSTEM VALUE VALUES (912002, 912002, 'active');"
                "INSERT INTO merchants.stores(id, name) OVERRIDING SYSTEM VALUE VALUES (912002, 'Peak Race Store');"
                "INSERT INTO merchants.store_owners(store_id, merchant_id) VALUES (912002, 912002);"
                "INSERT INTO fulfillment.captains(person_id, active, available_until, availability_revision) VALUES (912004, true, clock_timestamp() + interval '2 hours', 1);"
                "SELECT public.prepare_test_captain(912004,'delivery');"
                "INSERT INTO geography.cities(id, country_code, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES (912091, 'YE', 'Sanaa', true, 1, 912001);"
                "INSERT INTO geography.service_areas(id, city_id, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES (912091, 912091, 'Sabeen', true, 1, 912001);"
                "SET session_replication_role = replica;"
                "INSERT INTO commerce.orders(id, request_id, customer_person_id, store_id, status, currency, total_minor, revision, handover_method, delivery_source, delivery_service_area_id, delivery_city_name, delivery_service_area_name, delivery_address, recipient_name)"
                " OVERRIDING SYSTEM VALUE VALUES"
                " (912101, '00000000-0000-4000-8000-000000912101', 912003, 912002, 'ready', 'YER', 500, 1, 'delivery', 'bthwani', 912091, 'Sanaa', 'Sabeen', 'R1', 'C1'),"
                " (912102, '00000000-0000-4000-8000-000000912102', 912003, 912002, 'ready', 'YER', 500, 1, 'delivery', 'bthwani', 912091, 'Sanaa', 'Sabeen', 'R2', 'C2'),"
                " (912103, '00000000-0000-4000-8000-000000912103', 912003, 912002, 'ready', 'YER', 500, 1, 'delivery', 'bthwani', 912091, 'Sanaa', 'Sabeen', 'R3', 'C3'),"
                " (912104, '00000000-0000-4000-8000-000000912104', 912003, 912002, 'ready', 'YER', 500, 1, 'delivery', 'bthwani', 912091, 'Sanaa', 'Sabeen', 'R4', 'C4');"
                "INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor) VALUES"
                " (912101, 'order_hold:912101', 'order_hold', 912101, 'YER', 500),"
                " (912102, 'order_hold:912102', 'order_hold', 912102, 'YER', 500),"
                " (912103, 'order_hold:912103', 'order_hold', 912103, 'YER', 500),"
                " (912104, 'order_hold:912104', 'order_hold', 912104, 'YER', 500);"
                "INSERT INTO fulfillment.deliveries(order_id, stage, captain_id, assignment_fenced, peak_override, peak_assigned_by, peak_reason) VALUES"
                " (912101, 'assigned', 912004, true, false, NULL, NULL),"
                " (912102, 'assigned', 912004, false, true, 912001, 'seed peak order 2');"
                "INSERT INTO fulfillment.deliveries(order_id, stage, offer_expires_at) VALUES"
                " (912103, 'offered', clock_timestamp() + interval '5 minutes'),"
                " (912104, 'offered', clock_timestamp() + interval '5 minutes');"
                "SET session_replication_role = origin;",
                "peak_dispatch_check",
            )
            def compete_peak_assign(order_id):
                peak_barrier.wait(timeout=15)
                return sql(
                    f"SELECT fulfillment.operator_assign_peak_delivery('00000000-0000-4000-8000-000000912001', {order_id}, 1, 912004, 'race final peak slot');",
                    "peak_dispatch_check",
                )
            peak_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                peak_results = list(pool.map(compete_peak_assign, [912103, 912104]))
            if sum(1 for r in peak_results if r == "409") != 1 or sum(1 for r in peak_results if r.startswith("{")) != 1:
                raise RuntimeError(f"Concurrent peak dispatch race failed: {peak_results}")
            sql("DROP DATABASE peak_dispatch_check;")

            # Independent connections race to lock the same accounting period.
            sql("CREATE DATABASE period_lock_check TEMPLATE refund_check;")
            period_op = "00000000-0000-4000-8000-000000000101"
            def compete_period_lock(req_key):
                period_barrier.wait(timeout=15)
                return sql(
                    f"SELECT finance.lock_accounting_period('{period_op}', '{req_key}', '2026-02', '2026-02-01T00:00:00Z', '2026-03-01T00:00:00Z', 'Race close');",
                    "period_lock_check",
                )
            period_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                period_results = list(pool.map(compete_period_lock, [
                    "00000000-0000-4000-8000-000000908901",
                    "00000000-0000-4000-8000-000000908902",
                ]))
            if sum(1 for r in period_results if r == "409") != 1 or sum(1 for r in period_results if r.startswith("{")) != 1:
                raise RuntimeError(f"Concurrent period lock race failed: {period_results}")
            sql("DROP DATABASE period_lock_check;")

            # A writer and a close must observe one serial order even when the
            # writer's outer statement started before the close committed.
            sql("CREATE DATABASE period_fence_check TEMPLATE refund_check;")
            try:
                period_db = "period_fence_check"
                def wait_for_period_lock(sentinel, holder, waiter=None):
                    deadline = time.monotonic() + 10
                    while sql(f"SELECT pg_try_advisory_xact_lock({sentinel});", period_db) != "f":
                        if holder.done() or time.monotonic() > deadline:
                            raise RuntimeError("Could not coordinate accounting fence")
                        time.sleep(0.02)
                    if waiter is not None:
                        while sql("SELECT EXISTS (SELECT FROM pg_stat_activity WHERE datname = current_database() "
                                  "AND application_name = 'period_fence_waiter' AND wait_event = 'advisory');", period_db) != "t":
                            if holder.done() or waiter.done() or time.monotonic() > deadline:
                                raise RuntimeError("Accounting fence did not block the competing statement")
                            time.sleep(0.02)

                with ThreadPoolExecutor(max_workers=2) as pool:
                    writer = pool.submit(sql, """BEGIN;
                        INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor, created_at)
                        VALUES (nextval('finance.entry_ids'), 'period-fence-first', 'topup', 1, 'YER', 100, '2025-01-15T00:00:00Z');
                        SELECT pg_advisory_xact_lock(995101); SELECT pg_sleep(3); COMMIT;""", period_db)
                    wait_for_period_lock(995101, writer)
                    closer = pool.submit(sql, """SET application_name = 'period_fence_waiter';
                        SELECT finance.lock_accounting_period('00000000-0000-4000-8000-000000000101',
                        '00000000-0000-4000-8000-000000995101', '2025-01',
                        '2025-01-01T00:00:00Z', '2025-02-01T00:00:00Z', 'Writer first');""", period_db)
                    wait_for_period_lock(995101, writer, closer)
                    writer.result()
                    if not closer.result().startswith("{"):
                        raise RuntimeError("Close after writer failed")

                with ThreadPoolExecutor(max_workers=2) as pool:
                    closer = pool.submit(sql, """BEGIN;
                        SELECT finance.lock_accounting_period('00000000-0000-4000-8000-000000000101',
                        '00000000-0000-4000-8000-000000995102', '2025-02',
                        '2025-02-01T00:00:00Z', '2025-03-01T00:00:00Z', 'Close first');
                        SELECT pg_advisory_xact_lock(995102); SELECT pg_sleep(3); COMMIT;""", period_db)
                    wait_for_period_lock(995102, closer)
                    writer = pool.submit(sql, """SET application_name = 'period_fence_waiter';
                        DO $$ BEGIN
                          BEGIN
                            INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor, created_at)
                            VALUES (nextval('finance.entry_ids'), 'period-fence-late', 'topup', 2, 'YER', 100, '2025-02-15T00:00:00Z');
                            RAISE EXCEPTION 'Write into concurrently closed period succeeded';
                          EXCEPTION WHEN serialization_failure THEN NULL; END;
                        END $$;""", period_db)
                    wait_for_period_lock(995102, closer, writer)
                    closer.result()
                    writer.result()
                if sql("SELECT count(*) FROM finance.journal_entries WHERE idempotency_key = 'period-fence-late';", period_db) != "0":
                    raise RuntimeError("Concurrent closed-period write persisted")

                sql("""INSERT INTO finance.accounts(id, owner_type, owner_id, account_kind, currency, balance_minor)
                    VALUES (995101, 'platform', 995101, 'clearing', 'YER', 0),
                           (995102, 'platform', 995101, 'revenue', 'YER', 1000);""", period_db)
                with ThreadPoolExecutor(max_workers=2) as pool:
                    closer = pool.submit(sql, """BEGIN;
                        SELECT pg_advisory_xact_lock(hashtextextended('finance.accounting-periods', 0));
                        SELECT pg_advisory_xact_lock(995103); SELECT pg_sleep(3);
                        SELECT finance.lock_accounting_period('00000000-0000-4000-8000-000000000101',
                        '00000000-0000-4000-8000-000000995103', '2025-03',
                        clock_timestamp() - interval '1 hour', clock_timestamp(), 'Adjustment race');
                        COMMIT;""", period_db)
                    wait_for_period_lock(995103, closer)
                    adjustment = pool.submit(sql, """SET application_name = 'period_fence_waiter';
                        SELECT finance.post_period_adjustment('00000000-0000-4000-8000-000000000101',
                        '00000000-0000-4000-8000-000000995104',
                        (SELECT id FROM finance.journal_entries WHERE idempotency_key = 'period-fence-first'),
                        995101, 995102, 100, 'Concurrent close');""", period_db)
                    wait_for_period_lock(995103, closer, adjustment)
                    closer.result()
                    if adjustment.result() != "409":
                        raise RuntimeError("Concurrent adjustment did not return conflict")
                if sql("SELECT count(*) FROM finance.period_adjustments WHERE request_id = "
                       "'00000000-0000-4000-8000-000000995104';", period_db) != "0":
                    raise RuntimeError("Conflicting adjustment persisted")
                with ThreadPoolExecutor(max_workers=2) as pool:
                    writer = pool.submit(sql, """BEGIN;
                        INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor, created_at)
                        VALUES (nextval('finance.entry_ids'), 'period-fence-rollback', 'topup', 3, 'YER', 100, '2024-01-15T00:00:00Z');
                        SELECT pg_advisory_xact_lock(995105); SELECT pg_sleep(3); ROLLBACK;""", period_db)
                    wait_for_period_lock(995105, writer)
                    closer = pool.submit(sql, """SET application_name = 'period_fence_waiter';
                        SELECT finance.lock_accounting_period('00000000-0000-4000-8000-000000000101',
                        '00000000-0000-4000-8000-000000995105', '2024-01',
                        '2024-01-01T00:00:00Z', '2024-02-01T00:00:00Z', 'Writer rolled back');""", period_db)
                    wait_for_period_lock(995105, writer, closer)
                    writer.result()
                    if not closer.result().startswith("{"):
                        raise RuntimeError("Close after writer rollback failed")
                if sql("SELECT count(*) FROM finance.journal_entries WHERE idempotency_key = 'period-fence-rollback';", period_db) != "0":
                    raise RuntimeError("Rolled back journal entry persisted")
                print("PASS concurrent accounting close and journal write fences")
            finally:
                sql("DROP DATABASE period_fence_check;")

            # Independent connections race for the final budget slot of a capped campaign.
            sql("CREATE DATABASE budget_check TEMPLATE refund_check;")
            sql(
                "INSERT INTO identity.identity_links(provider_subject, person_id) VALUES('00000000-0000-4000-8000-000000902002', 902002);"
                "INSERT INTO identity.store_access_grants(person_id, store_id) VALUES(902002, 902002);"
                "INSERT INTO promotions.coupons(id, store_id, code, title, discount_type, discount_value, currency, max_redemptions, active, starts_at, expires_at)"
                " OVERRIDING SYSTEM VALUE VALUES(907901, 902002, 'RACECAP', 'Race Cap', 'fixed_minor', 50, 'YER', 10, true, clock_timestamp() - interval '1 hour', clock_timestamp() + interval '7 days');"
                "SET session_replication_role = replica;"
                "INSERT INTO commerce.orders(id, request_id, customer_person_id, store_id, status, currency, total_minor) OVERRIDING SYSTEM VALUE VALUES"
                " (907911, '00000000-0000-4000-8000-000000907911', 900102, 902002, 'pending', 'YER', 400),"
                " (907912, '00000000-0000-4000-8000-000000907912', 900102, 902002, 'pending', 'YER', 400);"
                "SET session_replication_role = origin;"
                "SELECT promotions.create_campaign_with_budget('00000000-0000-4000-8000-000000902002', 902002, 907901, 'Race Cap 50', clock_timestamp() - interval '5 minutes', clock_timestamp() + interval '1 day', false, 50, 'YER');",
                "budget_check",
            )
            race_budget_sql = """
                CREATE FUNCTION pg_temp.try_budget(target bigint) RETURNS text LANGUAGE plpgsql AS $$
                BEGIN
                    RETURN promotions.redeem_order_coupon(902002, 'RACECAP', target)::text;
                EXCEPTION WHEN serialization_failure THEN RETURN 'conflict';
                END $$;
                SELECT pg_temp.try_budget(%d);
            """
            def compete_budget(order_id):
                budget_barrier.wait(timeout=15)
                return sql(race_budget_sql % order_id, "budget_check")
            budget_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                budget_results = list(pool.map(compete_budget, [907911, 907912]))
            if sorted(budget_results) != ["50", "conflict"]:
                raise RuntimeError(f"Concurrent budget cap race failed: {budget_results}")
            if sql("SELECT enabled::text||':'||spent_minor::text FROM promotions.campaigns WHERE coupon_id=907901;", "budget_check") != "false:50":
                raise RuntimeError("Concurrent budget cap winner did not auto-pause at 50")
            sql("DROP DATABASE budget_check;")

            # Independent connections race to review the same shipment discrepancy.
            sql("CREATE DATABASE discrepancy_check TEMPLATE refund_check;")
            disc_actor = "00000000-0000-4000-8000-000000902002"
            disc_root = "00000000-0000-4000-8000-000000902006"
            disc_branch = "00000000-0000-4000-8000-000000906090"
            disc_ship = "00000000-0000-4000-8000-000000906900"
            disc_id = "00000000-0000-4000-8000-000000906901"
            sql(
                f"INSERT INTO identity.identity_links(provider_subject, person_id) VALUES('{disc_actor}', 902002);"
                "INSERT INTO identity.store_access_grants(person_id, store_id) VALUES(902002, 902002);"
                f"INSERT INTO merchants.store_branches(store_id, id, name, address, service_area_id, enabled) VALUES(902002, '{disc_branch}', 'Race Branch', 'Address', 902002, true);"
                f"UPDATE inventory.stock SET available_qty = 20 WHERE id = '{disc_root}';",
                "discrepancy_check",
            )
            race_ship = sql(
                f"SELECT inventory.record_stock_shipment_lot('{disc_actor}', 902002, 902002, '{disc_ship}', NULL, '{disc_root}', '{disc_branch}', 'dispatch', 10, 'RACE-SHIP-1', NULL, false);",
                "discrepancy_check",
            )
            race_report = sql(
                f"SELECT inventory.report_shipment_discrepancy('{disc_actor}', 902002, 902002, '{disc_ship}', '{disc_id}', 'damaged', 2, 'Race damage', NULL, true);",
                "discrepancy_check",
            )
            if not race_ship.startswith("{") or not race_report.startswith("{"):
                raise RuntimeError(f"Discrepancy race setup failed: ship={race_ship} report={race_report}")
            def compete_discrepancy_review(args):
                req_key, decision = args
                disc_barrier.wait(timeout=15)
                return sql(
                    f"SELECT inventory.review_shipment_discrepancy('{disc_actor}', 902002, 902002, '{disc_ship}', '{disc_id}', '{req_key}', '{decision}', 'Race review');",
                    "discrepancy_check",
                )
            disc_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                disc_results = list(pool.map(compete_discrepancy_review, [
                    ("00000000-0000-4000-8000-000000906911", "approve"),
                    ("00000000-0000-4000-8000-000000906912", "reject"),
                ]))
            conflicts = sum(1 for res in disc_results if res == "409")
            winners = [res for res in disc_results if res.startswith("{")]
            if conflicts != 1 or len(winners) != 1:
                raise RuntimeError(f"Concurrent discrepancy review race failed: {disc_results}")
            sql("DROP DATABASE discrepancy_check;")

            # Independent connections compete for the same report and review.
            sql("CREATE DATABASE product_report_check TEMPLATE refund_check;")
            report_customer = "00000000-0000-4000-8000-000000902001"
            report_operator = "00000000-0000-4000-8000-000000000101"
            report_version = sql(
                f"SELECT support.prepare_product_report('{report_customer}',902002)->>'version';",
                "product_report_check")
            report_key = "00000000-0000-4000-8000-000000982001"
            def compete_report(body):
                report_barrier.wait(timeout=15)
                return json.loads(sql(
                    f"SELECT support.create_product_report('{report_customer}',902002,'{report_key}',"
                    f"'{report_version}','{body}');", "product_report_check"))
            report_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                report_results = list(pool.map(compete_report, ["Wrong unit", "Wrong unit"]))
            if report_results[0] != report_results[1] or not isinstance(report_results[0], dict):
                raise RuntimeError("Concurrent product report replay failed")
            report_id = report_results[0]["id"]
            review_version = sql(
                f"SELECT entry->>'version' FROM jsonb_array_elements(catalog.product_report_queue("
                f"'{report_operator}',NULL)->'items') entry WHERE (entry->>'caseId')::bigint={report_id};",
                "product_report_check")
            def compete_review(index):
                review_barrier.wait(timeout=15)
                key = f"00000000-0000-4000-8000-{982010 + index:012d}"
                return json.loads(sql(
                    f"SELECT catalog.review_product_report('{report_operator}',{report_id},'{key}',"
                    f"'{review_version}','confirmed','Reviewed');", "product_report_check"))
            review_barrier = Barrier(2)
            with ThreadPoolExecutor(max_workers=2) as pool:
                review_results = list(pool.map(compete_review, [0, 1]))
            if sum(isinstance(result, dict) for result in review_results) != 1 or 409 not in review_results:
                raise RuntimeError("Concurrent product report decisions did not conflict")
            if sql("SELECT count(*) FROM catalog.product_report_reviews;", "product_report_check") != "1":
                raise RuntimeError("Concurrent product report decisions duplicated the review")
            sql("DROP DATABASE product_report_check;")

            # Concurrent first publication and exact replay share the same Store lock.
            sql("INSERT INTO identity.identity_links(provider_subject,person_id) "
                "VALUES ('00000000-0000-4000-8000-000000902002',902002); "
                "INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002);",
                "refund_check")
            # Exercise independent transactions against the same physical location.
            sql("CREATE DATABASE reorder_check TEMPLATE refund_check;")
            reorder_actor = "00000000-0000-4000-8000-000000902002"
            reorder_stock = "00000000-0000-4000-8000-000000902006"
            sql(f"UPDATE inventory.stock SET available_qty=10 WHERE id='{reorder_stock}';", "reorder_check")
            reorder_finance = sql("SELECT count(*) FROM finance.journal_entries;", "reorder_check")
            reorder_purchases = sql("SELECT count(*) FROM inventory.purchase_orders;", "reorder_check")
            def set_reorder(expected, threshold):
                return json.loads(sql(
                    f"SET ROLE scope_runtime; SELECT inventory.owner_reorder_threshold('{reorder_actor}',"
                    f"902002,902002,'{reorder_stock}',{expected},'unit',{threshold},true);", "reorder_check"))
            initial = set_reorder(0, 5)
            if not isinstance(initial, dict) or initial["location"]["revision"] != "1":
                raise RuntimeError("Could not initialize reorder threshold")
            reorder_barrier = Barrier(2)
            def compete_reorder(threshold):
                reorder_barrier.wait(timeout=15)
                return set_reorder(1, threshold)
            with ThreadPoolExecutor(max_workers=2) as pool:
                competing = list(pool.map(compete_reorder, (6, 7)))
            if sum(isinstance(v, dict) for v in competing) != 1 or 409 not in competing:
                raise RuntimeError("Concurrent reorder edits did not conflict")
            # A balance writer holds the stock lock while a threshold edit waits.
            with ThreadPoolExecutor(max_workers=1) as pool:
                writer = pool.submit(sql, f"BEGIN; SET LOCAL application_name='bthwani-reorder-balance'; "
                    f"UPDATE inventory.stock SET available_qty=4 WHERE id='{reorder_stock}'; "
                    "SELECT pg_sleep(1.5); COMMIT;", "reorder_check")
                deadline = time.monotonic() + 12
                while sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name="
                          "'bthwani-reorder-balance' AND wait_event='PgSleep');", "reorder_check") != "t":
                    if writer.done():
                        writer.result()
                        raise RuntimeError("Reorder balance writer did not hold its lock")
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Reorder balance writer did not start")
                    time.sleep(0.02)
                edit_result = set_reorder(2, 8)
                writer.result(timeout=15)
            if not isinstance(edit_result, dict) or edit_result["location"]["availableQty"] != 4:
                raise RuntimeError("Reorder edit ignored a concurrent balance")
            if sql(f"SELECT count(*) FROM notifications.reorder_alerts WHERE stock_id='{reorder_stock}' "
                   "AND resolved_at IS NULL;", "reorder_check") != "1":
                raise RuntimeError("Concurrent reorder writes duplicated or lost the episode")
            reorder_id = int(sql(f"SELECT id FROM notifications.reorder_alerts WHERE stock_id='{reorder_stock}' "
                                 "AND resolved_at IS NULL;", "reorder_check"))
            reorder_barrier = Barrier(2)
            def read_reorder(_):
                reorder_barrier.wait(timeout=15)
                return json.loads(sql(f"SET ROLE scope_runtime; SELECT notifications.read_reorder_alert("
                    f"'{reorder_actor}',902002,{reorder_id});", "reorder_check"))
            with ThreadPoolExecutor(max_workers=2) as pool:
                reads = list(pool.map(read_reorder, (0, 1)))
            if reads[0] != reads[1] or not reads[0]["read"] or sql(
                    f"SELECT count(*) FROM notifications.reorder_alert_reads WHERE alert_id={reorder_id};",
                    "reorder_check") != "1":
                raise RuntimeError("Concurrent reorder acknowledgement did not replay")
            sql(f"UPDATE inventory.stock SET available_qty=8 WHERE id='{reorder_stock}';", "reorder_check")
            if sql(f"SELECT count(*) FROM notifications.reorder_alerts WHERE stock_id='{reorder_stock}' "
                   "AND resolved_at IS NULL;", "reorder_check") != "0":
                raise RuntimeError("Concurrent reorder episode failed to resolve")
            if sql("SELECT count(*) FROM finance.journal_entries;", "reorder_check") != reorder_finance or sql(
                    "SELECT count(*) FROM inventory.purchase_orders;", "reorder_check") != reorder_purchases:
                raise RuntimeError("Reorder alert created a financial entry or purchase order")
            sql("DROP DATABASE reorder_check;")

            sql("CREATE DATABASE allergen_check TEMPLATE refund_check;")
            allergen_actor = "00000000-0000-4000-8000-000000902002"
            allergen_version = sql(
                f"SELECT catalog.owner_offer_allergens('{allergen_actor}',902002,902002)->>'identityVersion';",
                "allergen_check")
            allergen_value = '{"contains":["Milk"],"mayContain":["Nuts"]}'
            def save_allergen(key, expected):
                return json.loads(sql(
                    f"SELECT catalog.save_offer_allergens('{allergen_actor}',902002,902002,'{key}',"
                    f"{expected},'{allergen_version}','{allergen_value}');", "allergen_check"))
            allergen_barrier = Barrier(2)
            def replay_allergen(_):
                allergen_barrier.wait(timeout=15)
                return save_allergen("00000000-0000-4000-8000-000000983001", 0)
            with ThreadPoolExecutor(max_workers=2) as pool:
                allergen_replays = list(pool.map(replay_allergen, [0, 1]))
            if allergen_replays[0] != allergen_replays[1] or not isinstance(allergen_replays[0], dict):
                raise RuntimeError("Concurrent allergen replay failed")
            allergen_barrier = Barrier(2)
            def compete_allergen(index):
                allergen_barrier.wait(timeout=15)
                return save_allergen(f"00000000-0000-4000-8000-{983010 + index:012d}", 1)
            with ThreadPoolExecutor(max_workers=2) as pool:
                allergen_results = list(pool.map(compete_allergen, [0, 1]))
            if sum(isinstance(result, dict) for result in allergen_results) != 1 or 409 not in allergen_results:
                raise RuntimeError("Concurrent allergen edits did not conflict")
            if sql("SELECT count(*) FROM catalog.offer_allergen_declarations;", "allergen_check") != "2":
                raise RuntimeError("Concurrent allergen edits duplicated history")
            def change_allergen_identity():
                sql("BEGIN; UPDATE catalog.products SET title='Concurrent item',revision=revision+1 WHERE id=902003; "
                    "SELECT pg_advisory_lock(910399); SELECT pg_sleep(2); COMMIT;", "allergen_check")
            with ThreadPoolExecutor(max_workers=1) as pool:
                writer = pool.submit(change_allergen_identity)
                deadline = time.monotonic() + 12
                while sql("SELECT pg_try_advisory_xact_lock(910399);", "allergen_check") != "f":
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Allergen identity writer did not acquire its lock")
                    time.sleep(0.05)
                if save_allergen("00000000-0000-4000-8000-000000983020", 2) != 409:
                    raise RuntimeError("Allergen save ignored an in-flight identity change")
                writer.result(timeout=15)
            if sql("SELECT catalog.public_offer_allergens(902002,902002)->'declaration';", "allergen_check") != "null":
                raise RuntimeError("Changed allergen identity remained public")
            sql("DROP DATABASE allergen_check;")
            # Checkout waits for an in-flight publication before capturing its version.
            def wait_for_policy_writer():
                deadline = time.monotonic() + 12
                while time.monotonic() < deadline:
                    if sql("SELECT pg_try_advisory_xact_lock(910299);", "refund_check") == "f":
                        return
                    time.sleep(0.05)
                raise RuntimeError("Policy concurrency fixture did not acquire its lock")

            def publish_while_locked():
                return sql("""
                    BEGIN;
                    DO $$ BEGIN
                     PERFORM content.change_store_page('00000000-0000-4000-8000-000000902002',902002,
                      'terms',0,'00000000-0000-4000-8000-000000980110','published','شروط أولى','');
                     PERFORM pg_advisory_xact_lock(910299);
                     PERFORM pg_sleep(2);
                    END $$;
                    COMMIT;
                """, "refund_check")

            with ThreadPoolExecutor(max_workers=2) as pool:
                writer = pool.submit(publish_while_locked)
                wait_for_policy_writer()
                sql("""
                    BEGIN;
                    DO $$ DECLARE created bigint; pages jsonb; BEGIN
                     created:=commerce.create_order_on_stock_typed('00000000-0000-4000-8000-000000902001',902002,
                      '00000000-0000-4000-8000-000000980111',ARRAY[902002::bigint],ARRAY[1],
                      NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
                     pages:=commerce.customer_order_store_policies('00000000-0000-4000-8000-000000902001',created);
                     IF created<=0 OR NOT coalesce(pages @> '[{"kind":"terms","revision":1}]'::jsonb,false)
                     THEN RAISE EXCEPTION 'Checkout missed the committed publication: %',pages; END IF;
                    END $$;
                    ROLLBACK;
                """, "refund_check")
                writer.result(timeout=15)

            page_barrier = Barrier(2)

            def publish_page(index):
                page_barrier.wait(timeout=15)
                return sql("SET ROLE scope_runtime; SELECT content.change_store_page("
                           "'00000000-0000-4000-8000-000000902002',902002,'faq',0,"
                           f"'00000000-0000-4000-8000-00000098003{index}','published','سؤال {index}','');",
                           "refund_check")

            with ThreadPoolExecutor(max_workers=2) as pool:
                page_results = list(pool.map(publish_page, (1, 2)))
            if page_results.count("409") != 1 or sum(r.startswith("{") for r in page_results) != 1:
                raise RuntimeError("Concurrent Store page publication did not enforce the revision")
            winner = 1 if page_results[0] != "409" else 2
            page_barrier = Barrier(2)

            def replay_page(_):
                page_barrier.wait(timeout=15)
                return sql("SET ROLE scope_runtime; SELECT content.change_store_page("
                           "'00000000-0000-4000-8000-000000902002',902002,'faq',0,"
                           f"'00000000-0000-4000-8000-00000098003{winner}','published','سؤال {winner}','');",
                           "refund_check")

            with ThreadPoolExecutor(max_workers=2) as pool:
                replays = list(pool.map(replay_page, (1, 2)))
            if replays != [page_results[winner - 1]] * 2 or sql(
                "SELECT count(*) FROM content.store_page_events WHERE store_id=902002 AND kind='faq';",
                "refund_check"
            ) != "1":
                raise RuntimeError("Store page replay changed the original publication")
            sql("DELETE FROM content.store_page_events WHERE store_id=902002; "
                "DELETE FROM identity.store_access_grants WHERE person_id=902002 AND store_id=902002; "
                "DELETE FROM identity.identity_links WHERE provider_subject='00000000-0000-4000-8000-000000902002';",
                "refund_check")

            alert_barrier = Barrier(2)

            def compete_for_offer_alert(_):
                alert_barrier.wait(timeout=15)
                return sql("SET ROLE scope_runtime; SELECT notifications.offer_alert("
                           "'00000000-0000-4000-8000-000000902001',902002,true,false)::text;", "refund_check")

            with ThreadPoolExecutor(max_workers=2) as pool:
                alert_results = list(pool.map(compete_for_offer_alert, (1, 2)))
            if alert_results[0] != alert_results[1] or sql(
                    "SELECT count(*) FROM notifications.offer_alerts WHERE customer_id=902001;", "refund_check") != "1":
                raise RuntimeError("Concurrent offer subscriptions were not idempotent")
            if sql("SELECT has_table_privilege('scope_runtime','notifications.offer_alerts','SELECT'),"
                   "has_function_privilege('scope_runtime','notifications.record_offer_alert(bigint)','EXECUTE');",
                   "refund_check") != "f|f":
                raise RuntimeError("Private offer alert internals are exposed")
            sql("DELETE FROM notifications.offer_alerts WHERE customer_id=902001;", "refund_check")
            # An alert save racing a catalogue withdrawal must recheck publication
            # after the Store edit releases its row lock.
            alert_lock = Barrier(2)

            def withdraw_offer():
                alert_lock.wait(timeout=15)
                return sql("BEGIN; SELECT id FROM catalog.store_items WHERE id=902002 FOR UPDATE; "
                           "SELECT pg_advisory_xact_lock(910052); SELECT pg_sleep(1); "
                           "UPDATE catalog.store_items SET available=false WHERE id=902002; COMMIT;", "refund_check")

            def subscribe_during_withdrawal():
                alert_lock.wait(timeout=15)
                deadline = time.monotonic() + 10
                while sql("SELECT pg_try_advisory_xact_lock(910052);", "refund_check") != "f":
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Catalogue edit did not acquire its lock")
                    time.sleep(0.02)
                return sql("SET lock_timeout='5s'; SET ROLE scope_runtime; SELECT notifications.offer_alert("
                           "'00000000-0000-4000-8000-000000902001',902002,true,false);", "refund_check")

            with ThreadPoolExecutor(max_workers=2) as pool:
                edit = pool.submit(withdraw_offer)
                subscribe = pool.submit(subscribe_during_withdrawal)
                edit.result()
                if subscribe.result() != "404":
                    raise RuntimeError("A withdrawn offer was subscribed concurrently")
            sql("UPDATE catalog.store_items SET available=true WHERE id=902002; "
                "DELETE FROM notifications.offer_alert_events;", "refund_check")

            sql("SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,true,false); "
                "UPDATE notifications.offer_alerts SET armed=true WHERE customer_id=902001; "
                "SELECT notifications.record_offer_alert(902002);", "refund_check")
            event_id = int(sql("SELECT id FROM notifications.offer_alert_events WHERE item_id=902002;", "refund_check"))
            worker_barrier = Barrier(2)

            def process_alert(_):
                worker_barrier.wait(timeout=15)
                return sql(f"SET ROLE scope_runtime; SELECT notifications.process_offer_alert_event({event_id});",
                           "refund_check")

            with ThreadPoolExecutor(max_workers=2) as pool:
                processed = list(pool.map(process_alert, (1, 2)))
            if sorted(processed) != ["f", "t"] or sql(
                    "SELECT notified_at IS NOT NULL FROM notifications.offer_alerts WHERE customer_id=902001;",
                    "refund_check") != "t":
                raise RuntimeError("Concurrent alert workers did not process exactly once")
            sql("DELETE FROM notifications.offer_alerts WHERE customer_id=902001;", "refund_check")

            # Separate committed changes must survive a delayed worker.
            sql("SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,true,false);",
                "refund_check")
            sql("UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000902006';",
                "refund_check")
            sql("UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';",
                "refund_check")
            if sql("SELECT string_agg(in_stock::text,',' ORDER BY id) FROM notifications.offer_alert_events "
                   "WHERE item_id=902002;", "refund_check") != "false,true":
                raise RuntimeError("Committed stock transitions were lost or reordered")
            drain_alerts = ("DO $$ DECLARE e bigint; BEGIN LOOP "
                            "SELECT id INTO e FROM notifications.next_offer_alert_events() id LIMIT 1; "
                            "EXIT WHEN e IS NULL; PERFORM notifications.process_offer_alert_event(e); END LOOP; END $$;")
            sql(drain_alerts, "refund_check")
            if sql("SELECT notified_at IS NOT NULL FROM notifications.offer_alerts WHERE customer_id=902001;",
                   "refund_check") != "t":
                raise RuntimeError("Delayed worker missed a committed restock")
            sql("DELETE FROM notifications.offer_alerts WHERE customer_id=902001;", "refund_check")

            # Independent branch writers must observe each other's committed stock
            # before recording the final offer state.
            sql("BEGIN; SET LOCAL session_replication_role=replica; "
                "DELETE FROM inventory.stock_lot_balances WHERE stock_id='00000000-0000-4000-8000-000000902006'; "
                "UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000902006'; "
                "INSERT INTO merchants.store_branches(store_id,id,name,address,service_area_id,enabled,pickup_public) "
                "VALUES (902002,'00000000-0000-4000-8000-000000930010','A','A',902002,true,true),"
                "(902002,'00000000-0000-4000-8000-000000930011','B','B',902002,true,true); "
                "INSERT INTO inventory.stock(id,sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id) "
                "VALUES ('00000000-0000-4000-8000-000000930012','00000000-0000-4000-8000-000000902005','unit',1,"
                "'00000000-0000-4000-8000-000000902006',902002,'00000000-0000-4000-8000-000000930010'),"
                "('00000000-0000-4000-8000-000000930013','00000000-0000-4000-8000-000000902005','unit',0,"
                "'00000000-0000-4000-8000-000000902006',902002,'00000000-0000-4000-8000-000000930011'); COMMIT;",
                "refund_check")
            sql("SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,true,false);",
                "refund_check")

            def empty_first_branch():
                return sql("BEGIN; UPDATE inventory.stock SET available_qty=0 "
                           "WHERE id='00000000-0000-4000-8000-000000930012'; "
                           "SELECT pg_advisory_xact_lock(910053); SELECT pg_sleep(1); COMMIT;", "refund_check")

            def fill_second_branch():
                deadline = time.monotonic() + 10
                while sql("SELECT pg_try_advisory_xact_lock(910053);", "refund_check") != "f":
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Branch writer did not acquire its lock")
                    time.sleep(0.02)
                return sql("SET lock_timeout='5s'; UPDATE inventory.stock SET available_qty=1 "
                           "WHERE id='00000000-0000-4000-8000-000000930013';", "refund_check")

            with ThreadPoolExecutor(max_workers=2) as pool:
                first = pool.submit(empty_first_branch)
                second = pool.submit(fill_second_branch)
                first.result()
                second.result()
            if sql("SELECT string_agg(in_stock::text,',' ORDER BY id) FROM notifications.offer_alert_events "
                   "WHERE item_id=902002;", "refund_check") != "true,true":
                raise RuntimeError("Concurrent branch updates produced a false stock transition")
            sql(drain_alerts, "refund_check")
            if sql("SELECT armed OR notified_at IS NOT NULL FROM notifications.offer_alerts WHERE customer_id=902001;",
                   "refund_check") != "f":
                raise RuntimeError("Concurrent branch updates sent an incorrect availability alert")
            # Hiding and showing a stocked pickup branch is not a restock.
            sql("UPDATE merchants.store_branches SET pickup_public=false WHERE id='00000000-0000-4000-8000-000000930011'; "
                "SELECT notifications.reconcile_offer_alert(902002);", "refund_check")
            sql(drain_alerts, "refund_check")
            sql("UPDATE merchants.store_branches SET pickup_public=true WHERE id='00000000-0000-4000-8000-000000930011'; "
                "SELECT notifications.reconcile_offer_alert(902002);", "refund_check")
            sql(drain_alerts, "refund_check")
            if sql("SELECT armed OR notified_at IS NOT NULL FROM notifications.offer_alerts WHERE customer_id=902001;",
                   "refund_check") != "f":
                raise RuntimeError("Branch visibility was treated as a stock loss")
            # Private branch stock must not mask a public branch's real restock.
            sql("BEGIN; INSERT INTO merchants.store_branches(store_id,id,name,address,service_area_id,enabled,pickup_public) "
                "VALUES (902002,'00000000-0000-4000-8000-000000930014','Private','Private',902002,true,false); "
                "INSERT INTO inventory.stock(id,sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id) "
                "VALUES ('00000000-0000-4000-8000-000000930015','00000000-0000-4000-8000-000000902005','unit',5,"
                "'00000000-0000-4000-8000-000000902006',902002,'00000000-0000-4000-8000-000000930014'); COMMIT;",
                "refund_check")
            sql(drain_alerts, "refund_check")
            # A hidden branch retains its stock history until its stock changes.
            sql("UPDATE merchants.store_branches SET pickup_public=false WHERE id='00000000-0000-4000-8000-000000930011'; "
                "SELECT notifications.reconcile_offer_alert(902002);", "refund_check")
            sql("UPDATE inventory.stock SET available_qty=4 WHERE id='00000000-0000-4000-8000-000000930015';",
                "refund_check")
            sql(drain_alerts, "refund_check")
            sql("UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000930013';",
                "refund_check")
            sql(drain_alerts, "refund_check")
            sql("UPDATE merchants.store_branches SET pickup_public=true WHERE id='00000000-0000-4000-8000-000000930011'; "
                "SELECT notifications.reconcile_offer_alert(902002);", "refund_check")
            sql(drain_alerts, "refund_check")
            sql("UPDATE inventory.stock SET available_qty=1 WHERE id='00000000-0000-4000-8000-000000930013';",
                "refund_check")
            sql(drain_alerts, "refund_check")
            if sql("SELECT notified_at IS NOT NULL FROM notifications.offer_alerts WHERE customer_id=902001;",
                   "refund_check") != "t":
                raise RuntimeError("A hidden branch's stock loss was forgotten")
            sql("SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,false,false); "
                "SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,true,false);",
                "refund_check")
            # A source that becomes public is observed before a later depletion.
            sql("BEGIN; UPDATE merchants.store_branches SET pickup_public=false "
                "WHERE id='00000000-0000-4000-8000-000000930011'; "
                "UPDATE merchants.store_branches SET pickup_public=true WHERE id='00000000-0000-4000-8000-000000930014'; "
                "UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000930015'; COMMIT;",
                "refund_check")
            sql(drain_alerts, "refund_check")
            if sql("SELECT armed OR notified_at IS NOT NULL FROM notifications.offer_alerts WHERE customer_id=902001;",
                   "refund_check") != "f":
                raise RuntimeError("Stock depleted before publication armed an alert")
            sql("BEGIN; UPDATE merchants.store_branches SET pickup_public=true "
                "WHERE id='00000000-0000-4000-8000-000000930011'; "
                "UPDATE merchants.store_branches SET pickup_public=false WHERE id='00000000-0000-4000-8000-000000930014'; "
                "UPDATE inventory.stock SET available_qty=5 WHERE id='00000000-0000-4000-8000-000000930015'; COMMIT;",
                "refund_check")
            sql(drain_alerts, "refund_check")
            sql("BEGIN; UPDATE merchants.store_branches SET pickup_public=false "
                "WHERE id='00000000-0000-4000-8000-000000930011'; "
                "UPDATE merchants.store_branches SET pickup_public=true WHERE id='00000000-0000-4000-8000-000000930014'; COMMIT;",
                "refund_check")
            sql("UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000930015';",
                "refund_check")
            sql(drain_alerts, "refund_check")
            if sql("SELECT armed FROM notifications.offer_alerts WHERE customer_id=902001;", "refund_check") != "t":
                raise RuntimeError("A newly public branch's depletion was missed")
            sql("UPDATE inventory.stock SET available_qty=5 WHERE id='00000000-0000-4000-8000-000000930015';",
                "refund_check")
            sql(drain_alerts, "refund_check")
            if sql("SELECT notified_at IS NOT NULL FROM notifications.offer_alerts WHERE customer_id=902001;",
                   "refund_check") != "t":
                raise RuntimeError("A newly public branch's restock was missed")
            sql("BEGIN; UPDATE merchants.store_branches SET pickup_public=true "
                "WHERE id='00000000-0000-4000-8000-000000930011'; "
                "UPDATE merchants.store_branches SET pickup_public=false WHERE id='00000000-0000-4000-8000-000000930014'; "
                "SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,false,false); "
                "SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,true,false); COMMIT;",
                "refund_check")
            # Depleting a private branch alone must not arm a public alert.
            sql("UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000930015';",
                "refund_check")
            sql(drain_alerts, "refund_check")
            if sql("SELECT armed OR notified_at IS NOT NULL FROM notifications.offer_alerts WHERE customer_id=902001;",
                   "refund_check") != "f":
                raise RuntimeError("Private stock armed a public alert")
            sql("UPDATE inventory.stock SET available_qty=4 WHERE id='00000000-0000-4000-8000-000000930015';",
                "refund_check")
            sql(drain_alerts, "refund_check")
            sql("UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000930013';",
                "refund_check")
            sql(drain_alerts, "refund_check")
            if sql("SELECT armed FROM notifications.offer_alerts WHERE customer_id=902001;", "refund_check") != "t":
                raise RuntimeError("Private stock masked public depletion")
            sql("UPDATE inventory.stock SET available_qty=1 WHERE id='00000000-0000-4000-8000-000000930013';",
                "refund_check")
            sql(drain_alerts, "refund_check")
            if sql("SELECT notified_at IS NOT NULL FROM notifications.offer_alerts WHERE customer_id=902001;",
                   "refund_check") != "t":
                raise RuntimeError("Private stock masked public restock")
            sql("BEGIN; SET LOCAL session_replication_role=replica; "
                "DELETE FROM notifications.offer_alerts WHERE customer_id=902001; "
                "DELETE FROM inventory.stock WHERE id IN ('00000000-0000-4000-8000-000000930012',"
                "'00000000-0000-4000-8000-000000930013','00000000-0000-4000-8000-000000930015'); "
                "DELETE FROM merchants.store_branches WHERE store_id=902002; "
                "UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006'; "
                "INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity) VALUES "
                "('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000902008',7),"
                "('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000902009',3); COMMIT;",
                "refund_check")

            # A worker must observe committed price and preference changes after
            # waiting for their owning row locks.
            actor = "'00000000-0000-4000-8000-000000902001'"
            sql(f"SELECT notifications.offer_price_alert({actor},902002,true,false); "
                "UPDATE catalog.store_items SET price_minor=80 WHERE id=902002;", "refund_check")

            def process_while_writer_holds_lock(write_sql, application, after_sleep="SELECT 1"):
                event = sql("SELECT id FROM notifications.offer_alert_events WHERE item_id=902002 ORDER BY id LIMIT 1;",
                            "refund_check")
                if not event:
                    raise RuntimeError("Price event was not queued")
                with ThreadPoolExecutor(max_workers=1) as pool:
                    writer = pool.submit(sql, f"BEGIN; SET LOCAL application_name='{application}'; "
                                         f"{write_sql}; SELECT pg_sleep(1.5); {after_sleep}; COMMIT;", "refund_check")
                    deadline = time.monotonic() + 10
                    while sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name="
                              f"'{application}' AND wait_event='PgSleep');", "refund_check") != "t":
                        if writer.done():
                            writer.result()
                            raise RuntimeError("Writer did not retain its lock")
                        if time.monotonic() >= deadline:
                            raise RuntimeError("Writer did not acquire its lock")
                        time.sleep(0.02)
                    processed = sql(f"SET lock_timeout='5s'; SELECT notifications.process_offer_alert_event({event});",
                                    "refund_check")
                    writer.result()
                if processed != "t":
                    raise RuntimeError("Concurrent price event was not processed")

            process_while_writer_holds_lock("UPDATE catalog.store_items SET price_minor=100 WHERE id=902002",
                                           "bthwani-price-rebound")
            if sql("SELECT notified_at IS NULL FROM notifications.offer_alerts "
                   "WHERE customer_id=902001 AND item_id=902002 AND kind='price';", "refund_check") != "t":
                raise RuntimeError("A concurrent price rebound produced a stale alert")
            sql("UPDATE catalog.store_items SET price_minor=80 WHERE id=902002;", "refund_check")
            process_while_writer_holds_lock("SELECT id FROM identity.people WHERE id=902001 FOR UPDATE",
                                           "bthwani-price-checkout", "UPDATE catalog.store_items SET price_minor=100 WHERE id=902002")
            if sql("SELECT notified_at IS NULL FROM notifications.offer_alerts "
                   "WHERE customer_id=902001 AND item_id=902002 AND kind='price';", "refund_check") != "t":
                raise RuntimeError("Checkout lock ordering produced a stale alert")
            sql("UPDATE catalog.store_items SET price_minor=80 WHERE id=902002;", "refund_check")
            process_while_writer_holds_lock(f"SELECT notifications.set_customer_preferences({actor},0,false,true)",
                                           "bthwani-price-preference")
            if sql("SELECT notified_at IS NULL FROM notifications.offer_alerts "
                   "WHERE customer_id=902001 AND item_id=902002 AND kind='price';", "refund_check") != "t":
                raise RuntimeError("A concurrent preference change delivered an alert")
            sql(f"SELECT notifications.set_customer_preferences({actor},1,true,true); "
                "SELECT notifications.reconcile_offer_alert(902002);", "refund_check")
            sql("DO $$ DECLARE e bigint; BEGIN FOR e IN SELECT id FROM notifications.next_offer_alert_events() id "
                "LOOP PERFORM notifications.process_offer_alert_event(e); END LOOP; END $$;", "refund_check")
            if sql("SELECT notified_price_minor FROM notifications.offer_alerts "
                   "WHERE customer_id=902001 AND item_id=902002 AND kind='price';", "refund_check") != "80":
                raise RuntimeError("Re-enabled price alert did not recover")
            sql("DELETE FROM notifications.offer_alerts WHERE customer_id=902001; "
                "DELETE FROM notifications.customer_notification_preferences WHERE customer_id=902001; "
                "DELETE FROM notifications.offer_alert_events WHERE item_id=902002; "
                "UPDATE catalog.store_items SET price_minor=100 WHERE id=902002;", "refund_check")

            # Store publication and consent boundaries must follow commit order.
            # A delivery also skips a locked withdrawal and rechecks after commit.
            sql(f"SELECT notifications.store_offer_follow({actor},902002,true); "
                f"SELECT notifications.set_customer_preferences({actor},0,true,false);", "refund_check")
            sql("""BEGIN; SET LOCAL session_replication_role=replica;
              INSERT INTO catalog.variants(id,product_id,label) OVERRIDING SYSTEM VALUE
               SELECT n,902003,'Synthetic marketing '||n FROM generate_series(980001,980004) n;
              INSERT INTO catalog.store_skus(id,variant_id,store_id)
               SELECT ('00000000-0000-4000-8000-000000'||n)::uuid,n,902002 FROM generate_series(980001,980004) n;
              INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
               SELECT ('00000000-0000-4000-8000-000000'||n)::uuid,
                ('00000000-0000-4000-8000-000000'||n)::uuid,'unit',10 FROM generate_series(980001,980004) n
               ON CONFLICT DO NOTHING;
              COMMIT;""", "refund_check")
            # Stock and SKU UUIDs must differ, while retaining reproducible IDs.
            sql("""BEGIN; SET LOCAL session_replication_role=replica;
              UPDATE inventory.stock SET id=('00000000-0000-4000-8000-000000'||(n+100))::uuid
               FROM generate_series(980001,980004) n WHERE sku_id=('00000000-0000-4000-8000-000000'||n)::uuid;
              INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id,available)
               SELECT n,902002,('00000000-0000-4000-8000-000000'||n)::uuid,'unit',100,'USD',
                ('00000000-0000-4000-8000-000000'||n)::uuid,
                ('00000000-0000-4000-8000-000000'||(n+100))::uuid,false FROM generate_series(980001,980004) n;
              COMMIT;""", "refund_check")

            def store_writer_with_lock(write_sql, application, action):
                with ThreadPoolExecutor(max_workers=1) as pool:
                    writer = pool.submit(sql, f"BEGIN; SET LOCAL application_name='{application}'; "
                                         f"{write_sql}; SELECT pg_sleep(1.5); COMMIT;", "refund_check")
                    deadline = time.monotonic() + 10
                    while sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name="
                              f"'{application}' AND wait_event='PgSleep');", "refund_check") != "t":
                        if writer.done():
                            writer.result()
                            raise RuntimeError("Store writer did not retain its lock")
                        if time.monotonic() >= deadline:
                            raise RuntimeError("Store writer did not acquire its lock")
                        time.sleep(0.02)
                    result = action(writer)
                    writer.result()
                    return result

            store_writer_with_lock(
                f"SELECT notifications.set_customer_preferences({actor},1,true,true)",
                "bthwani-store-reenable",
                lambda _: sql("SET lock_timeout='5s'; UPDATE catalog.store_items SET available=true WHERE id=980001;",
                              "refund_check"))
            if sql("SELECT p.first_public_at>=n.store_marketing_since FROM catalog.offer_publications p "
                   "JOIN notifications.customer_notification_preferences n ON n.customer_id=902001 "
                   "WHERE p.item_id=980001;", "refund_check") != "t":
                raise RuntimeError("Publication crossed the re-enable boundary")
            sql(f"SELECT notifications.set_customer_preferences({actor},2,true,false);", "refund_check")
            store_writer_with_lock(
                "SET CONSTRAINTS catalog.flush_offer_publications IMMEDIATE; "
                "UPDATE catalog.store_items SET available=true WHERE id=980002",
                "bthwani-store-publication",
                lambda _: sql(f"SET lock_timeout='5s'; SELECT notifications.set_customer_preferences({actor},3,true,true);",
                              "refund_check"))
            sql("SELECT notifications.fanout_store_offer(980002);", "refund_check")
            if sql("SELECT EXISTS(SELECT FROM notifications.store_offer_messages "
                   "WHERE customer_id=902001 AND item_id=980002);", "refund_check") != "f":
                raise RuntimeError("A publication made while disabled was delivered after re-enable")
            sql("UPDATE catalog.store_items SET available=true WHERE id=980003; "
                "SELECT notifications.fanout_store_offer(980003); "
                "UPDATE notifications.store_offer_messages SET expires_at='2030-01-03 12:00+03' "
                "WHERE customer_id=902001 AND item_id=980003;", "refund_check")

            def deliver_during_withdrawal(writer):
                result = sql("SET lock_timeout='500ms'; SELECT notifications.deliver_store_offer("
                             "902001,980003,'2030-01-02 12:00+03');", "refund_check")
                if writer.done() or result != "t":
                    raise RuntimeError("Delivery waited on a locked withdrawal")
            store_writer_with_lock("UPDATE catalog.store_items SET available=false WHERE id=980003",
                                   "bthwani-store-withdrawal", deliver_during_withdrawal)
            sql("SELECT notifications.deliver_store_offer(902001,980003,'2030-01-02 12:01+03');", "refund_check")
            if sql("SELECT EXISTS(SELECT FROM notifications.store_offer_messages "
                   "WHERE customer_id=902001 AND item_id=980003);", "refund_check") != "f":
                raise RuntimeError("A withdrawn offer was delivered")

            sql("UPDATE catalog.store_items SET available=true WHERE id=980004; "
                "SELECT notifications.fanout_store_offer(980004); "
                "UPDATE notifications.store_offer_messages SET expires_at='2030-01-03 12:00+03' "
                "WHERE customer_id=902001 AND item_id=980004;", "refund_check")
            store_writer_with_lock(
                f"SELECT notifications.set_customer_preferences({actor},4,true,false)",
                "bthwani-store-optout",
                lambda _: sql("SET lock_timeout='5s'; SELECT notifications.deliver_store_offer("
                              "902001,980004,'2030-01-02 12:00+03');", "refund_check"))
            if sql("SELECT EXISTS(SELECT FROM notifications.store_offer_messages "
                   "WHERE customer_id=902001 AND item_id=980004);", "refund_check") != "f":
                raise RuntimeError("A concurrent opt-out delivered an offer")

            # Publishing an empty Store concurrently with its first Offer must
            # record visibility whichever transaction commits last.
            sql("""BEGIN; SET LOCAL session_replication_role=replica;
              INSERT INTO merchants.stores(id,name)
               SELECT n,'Synthetic concurrent Store '||n FROM generate_series(980010,980011) n;
              INSERT INTO merchants.store_owners(store_id,merchant_id)
               SELECT n,902002 FROM generate_series(980010,980011) n;
              INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage)
               SELECT n,('00000000-0000-4000-8000-000000'||n)::uuid,'Synthetic Store','City','Address','submitted'
               FROM generate_series(980010,980011) n;
              INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled)
               SELECT n,true,false FROM generate_series(980010,980011) n;
              INSERT INTO catalog.store_skus(id,variant_id,store_id)
               SELECT ('00000000-0000-4000-8000-000000'||(n+100))::uuid,n-9,n
               FROM generate_series(980010,980011) n;
              INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
               SELECT ('00000000-0000-4000-8000-000000'||(n+200))::uuid,
                ('00000000-0000-4000-8000-000000'||(n+100))::uuid,'unit',10
               FROM generate_series(980010,980011) n;
              COMMIT;""", "refund_check")

            def first_offer(store):
                return ("INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id) "
                        f"VALUES ({store},{store},'00000000-0000-4000-8000-000000{store+300}','unit',100,'USD',"
                        f"'00000000-0000-4000-8000-000000{store+100}',"
                        f"'00000000-0000-4000-8000-000000{store+200}')")

            def publish_store(store):
                return f"UPDATE merchants.store_drafts SET stage='published',published_at=now() WHERE store_id={store}"

            store_writer_with_lock(publish_store(980010), "bthwani-empty-store-first",
                                   lambda _: sql(first_offer(980010) + ";", "refund_check"))
            store_writer_with_lock(first_offer(980011), "bthwani-first-offer-first",
                                   lambda _: sql(publish_store(980011) + ";", "refund_check"))
            if sql("SELECT count(*) FROM catalog.offer_publications WHERE item_id IN (980010,980011) "
                   "AND first_public_at IS NOT NULL;", "refund_check") != "2":
                raise RuntimeError("Concurrent Store publication missed its first Offer")

            list_barrier = Barrier(2)

            def compete_for_shopping_lists(index):
                list_barrier.wait(timeout=15)
                document = json.dumps([{"id": f"00000000-0000-4000-8000-00000090500{index}",
                                        "name": f"List {index}",
                                        "items": [{"storeId": 902002, "itemId": 902002, "quantity": 1}]}])
                return sql("SET ROLE scope_runtime; SELECT CASE WHEN jsonb_typeof(result)='object' "
                           "THEN result->>'revision' ELSE result::text END FROM (SELECT "
                           "discovery.shopping_lists('00000000-0000-4000-8000-000000902001',0,"
                           f"'{document}'::jsonb) AS result) q;", "refund_check")

            with ThreadPoolExecutor(max_workers=2) as pool:
                list_results = list(pool.map(compete_for_shopping_lists, (1, 2)))
            if sorted(list_results) != ["1", "409"]:
                raise RuntimeError("Concurrent shopping-list edits did not enforce the revision")
            sql("DELETE FROM discovery.shopping_lists WHERE customer_id=902001;", "refund_check")

            sql((ROOT / "backend/internal/modules/catalog/testdata/discovery_measured_offers_verify.sql").read_text(), "refund_check")
            # Limit edits and checkout serialize on the same offer row in either order.
            sql("CREATE DATABASE purchase_limit_race TEMPLATE refund_check;")
            sql("INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
                "('00000000-0000-4000-8000-000000902002',902002); "
                "INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);",
                "purchase_limit_race")
            owner = "'00000000-0000-4000-8000-000000902002'"
            buyer = "'00000000-0000-4000-8000-000000902001'"
            def change_limit(value):
                return (f"SELECT catalog.set_offer_purchase_limit({owner},902002,902002,"
                        f"(SELECT revision FROM catalog.store_items WHERE id=902002),{value});")
            def place_order(key):
                return (f"SELECT commerce.create_order_on_stock_typed({buyer},902002,"
                        f"'{key}',ARRAY[902002::bigint],ARRAY[2],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);")
            def while_locked(first, second, name):
                with ThreadPoolExecutor(max_workers=1) as pool:
                    writer = pool.submit(sql, f"BEGIN; SET LOCAL application_name='{name}'; "
                                         f"{first} SELECT pg_sleep(1.5); COMMIT;", "purchase_limit_race")
                    deadline = time.monotonic() + 10
                    while sql(f"SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='{name}' "
                              "AND wait_event='PgSleep');", "purchase_limit_race") != "t":
                        if writer.done():
                            writer.result()
                            raise RuntimeError("Purchase limit writer did not retain its lock")
                        if time.monotonic() >= deadline:
                            raise RuntimeError("Purchase limit writer did not acquire its lock")
                        time.sleep(0.02)
                    result = sql("SET lock_timeout='5s'; " + second, "purchase_limit_race")
                    writer.result()
                    return result
            if while_locked(change_limit(1), place_order("00000000-0000-4000-8000-000000982101"),
                            "bthwani-limit-first") != "-7":
                raise RuntimeError("Checkout ignored the committed purchase limit")
            sql(change_limit(2), "purchase_limit_race")
            if while_locked(place_order("00000000-0000-4000-8000-000000982102"), change_limit(1),
                            "bthwani-checkout-first") != "-1":
                raise RuntimeError("Concurrent limit edit ignored the checkout revision")

            # Two customers compete for three eligible units; seven expired units
            # must never satisfy either reservation.
            barrier = Barrier(2)

            def checkout_saleable(customer):
                barrier.wait(timeout=15)
                return sql(
                    "SELECT commerce.create_order_on_stock_typed("
                    f"'00000000-0000-4000-8000-000000{customer}',902002,"
                    f"'00000000-0000-4000-8000-000000{customer + 10}',"
                    "ARRAY[902002::bigint],ARRAY[2],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",
                    "refund_check",
                )

            with ThreadPoolExecutor(max_workers=2) as pool:
                results = list(pool.map(checkout_saleable, [902001, 902003]))
            if results.count("-3") != 1 or sum(int(result) > 0 for result in results) != 1:
                raise RuntimeError("Concurrent checkout did not enforce saleable stock")
            winner = [902001, 902003][next(i for i, result in enumerate(results) if int(result) > 0)]
            replay = sql(
                "SELECT commerce.create_order_on_stock_typed("
                f"'00000000-0000-4000-8000-000000{winner}',902002,"
                f"'00000000-0000-4000-8000-000000{winner + 10}',"
                "ARRAY[902002::bigint],ARRAY[2],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);",
                "refund_check",
            )
            if replay != next(result for result in results if int(result) > 0):
                raise RuntimeError("Checkout retry did not return the original order")
            if sql("SELECT quantity FROM inventory.stock_lot_balances WHERE "
                   "lot_id='00000000-0000-4000-8000-000000902008';", "refund_check") != "7":
                raise RuntimeError("Concurrent checkout consumed expired stock")
            sql((ROOT / "backend/internal/modules/commerce/testdata/delivery_threshold_checkout_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/commerce/testdata/delivery_base_fee_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/finance/testdata/delivery_funding_agreement_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/offer_creation_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/offer_comparison_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/product_content_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/inventory/testdata/stock_count_approvals_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/import_receipts_verify.sql").read_text(), "refund_check")
            sql((FINANCE_TESTS / "mixed_return_evidence_verify.sql").read_text(), "refund_check")
            sql((FINANCE_TESTS / "discounted_refund_seed.sql").read_text(), "refund_check")
            sql((FINANCE_TESTS / "discounted_refund_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/support/testdata/responsibility_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/support/testdata/captain_appeals_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/support/testdata/recorded_ride_rating_appeal_verify.sql").read_text(), "refund_check")
            sql((ROOT / "backend/internal/modules/support/testdata/recorded_delivery_rating_appeal_verify.sql").read_text(), "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-delivery-appeal-races.py"))["verify"](sql, "refund_check")
            sql((ROOT / "backend/internal/modules/mobility/testdata/ride_offers_verify.sql").read_text(), "refund_check")
            runpy.run_path(str(ROOT / "tools/verify-ride-offer-races.py"))["verify"](sql, "refund_check")
            sql((ROOT / "backend/internal/modules/catalog/testdata/smart_collections_verify.sql").read_text(), "refund_check")

            # Competing customer selections must commit one fare and one Captain.
            previous_gate = sql("SELECT active FROM fulfillment.vehicle_assignment_activation WHERE id=1;", "refund_check")
            fare_customer = "00000000-0000-4000-8000-000000930001"
            fare_captains = ("00000000-0000-4000-8000-000000930002", "00000000-0000-4000-8000-000000930003")
            sql(f"""
              SET session_replication_role=replica;
              INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES(930001),(930002),(930003);
              INSERT INTO identity.identity_links(provider_subject,person_id)
                VALUES('{fare_customer}',930001),('{fare_captains[0]}',930002),('{fare_captains[1]}',930003);
              INSERT INTO fulfillment.captains(person_id,active,availability_revision,available_until,service)
                VALUES(930002,true,1,clock_timestamp()+interval '10 minutes','passenger'),
                      (930003,true,1,clock_timestamp()+interval '10 minutes','passenger');
              INSERT INTO geography.cities(id,country_code,name,active,created_by) VALUES(930010,'YE','Race city',true,930001);
              INSERT INTO geography.service_areas(id,city_id,name,active,created_by) VALUES(930011,930010,'Race area',true,930001);
              UPDATE fulfillment.vehicle_assignment_activation SET active=false WHERE id=1;
              SET session_replication_role=origin;
              SELECT mobility.request_ride('{fare_customer}',930011,'A',930011,'B','economy',
                '00000000-0000-4000-8000-000000930011',NULL,NULL,NULL,NULL,NULL,NULL)->>'id';
            """, "refund_check")
            fare_ride = int(sql("SELECT id FROM mobility.rides WHERE request_id='00000000-0000-4000-8000-000000930011';", "refund_check"))
            fare_revision = int(sql(f"SELECT revision FROM mobility.rides WHERE id={fare_ride};", "refund_check"))
            fare_offers = []
            for subject, amount in zip(fare_captains, (30000, 40000)):
                offer = sql(f"SET ROLE scope_runtime; SELECT mobility.submit_ride_offer('{subject}',{fare_ride},"
                            f"{fare_revision},{amount},NULL,NULL,NULL);", "refund_check")
                fare_offers.append(json.loads(offer)["id"])
            fare_barrier = Barrier(2)

            def select_fare_race(offer_id):
                fare_barrier.wait(timeout=15)
                return sql(f"SET ROLE scope_runtime; SELECT mobility.select_ride_offer('{fare_customer}',"
                           f"{fare_ride},{fare_revision},{offer_id});", "refund_check")

            with ThreadPoolExecutor(max_workers=2) as pool:
                fare_results = list(pool.map(select_fare_race, fare_offers))
            if fare_results.count("409") != 1 or json.loads(next(v for v in fare_results if v != "409"))["status"] != "assigned":
                raise RuntimeError("Competing fare selections did not produce one assignment")
            if sql(f"SELECT count(*) FROM mobility.ride_fare_offers WHERE ride_id={fare_ride} AND selected_at IS NOT NULL;",
                   "refund_check") != "1":
                raise RuntimeError("Competing fare selections recorded multiple offers")
            sql(f"UPDATE fulfillment.vehicle_assignment_activation SET active={'true' if previous_gate == 't' else 'false'} WHERE id=1;", "refund_check")

            # Decision #296: 2-connection race submitting the same active captain appeal target yields 1 success and 1 conflict.
            appeal_cap_sub = "00000000-0000-4000-8000-000000009601"
            sql(
                "INSERT INTO identity.people(id) VALUES (960101) ON CONFLICT (id) DO NOTHING; "
                f"INSERT INTO identity.identity_links(provider_subject, person_id) VALUES ('{appeal_cap_sub}', 960101) ON CONFLICT (provider_subject) DO NOTHING; "
                "INSERT INTO fulfillment.captains(person_id, active, availability_revision) VALUES (960101, true, 1) ON CONFLICT (person_id) DO UPDATE SET active = true;",
                "refund_check",
            )
            appeal_barrier = Barrier(2)

            def submit_appeal_race(idx):
                appeal_barrier.wait(timeout=15)
                key = f"20000000-0000-4000-8000-00000000960{idx}"
                return sql(
                    f"SET ROLE scope_runtime; SELECT support.submit_captain_appeal("
                    f"'{appeal_cap_sub}','{key}','decision','race:target:96','قرار تجريبي','اعتراض متزامن');",
                    "refund_check",
                )

            with ThreadPoolExecutor(max_workers=2) as pool:
                appeal_race = list(pool.map(submit_appeal_race, (1, 2)))
            if appeal_race.count("409") != 1:
                raise RuntimeError(f"Expected 1 conflict in concurrent captain appeal race, got {appeal_race}")
            race_appeal_id = json.loads(next(r for r in appeal_race if r != "409"))["id"]
            sql(
                f"ALTER TABLE support.captain_appeals DISABLE TRIGGER preserve_captain_appeal_original_trg; "
                f"DELETE FROM support.captain_appeals WHERE id={race_appeal_id}; "
                f"ALTER TABLE support.captain_appeals ENABLE TRIGGER preserve_captain_appeal_original_trg;",
                "refund_check",
            )

            # A repeated review replays once, and competing revisions cannot both commit.
            support_op = "00000000-0000-4000-8000-000000000101"
            support_customer = "00000000-0000-4000-8000-000000000102"
            case_id = int(sql(f"SET ROLE scope_runtime; SELECT support.create_case('{support_customer}',900101,"
                              "'00000000-0000-4000-8000-000000000410','Concurrent review','Synthetic case',900101)->>'id';",
                              "refund_check"))
            evidence_version = sql(f"SET ROLE scope_runtime; SELECT support.read_responsibility('{support_op}',{case_id},NULL)"
                                   "->>'evidenceVersion';", "refund_check")
            entries_before = sql("SELECT count(*) FROM finance.journal_entries;", "refund_check")

            def review_request(key, revision):
                return sql(f"SET ROLE scope_runtime; SELECT support.write_responsibility('{support_op}',{case_id},"
                           f"'00000000-0000-4000-8000-{key:012}',{revision},'{evidence_version}',"
                           "'unresolved','Concurrent evidence review',true);", "refund_check")

            review_barrier = Barrier(2)

            def repeat_review(_):
                review_barrier.wait(timeout=15)
                return review_request(411, 0)

            with ThreadPoolExecutor(max_workers=2) as pool:
                repeated = list(pool.map(repeat_review, range(2)))
            if repeated[0] != repeated[1] or json.loads(repeated[0])["revision"] != 1:
                raise RuntimeError("Concurrent support review did not replay")
            review_barrier = Barrier(2)

            def compete_review(key):
                review_barrier.wait(timeout=15)
                return review_request(key, 1)

            with ThreadPoolExecutor(max_workers=2) as pool:
                competing = list(pool.map(compete_review, (412, 413)))
            if competing.count("409") != 1 or json.loads(next(v for v in competing if v != "409"))["revision"] != 2:
                raise RuntimeError("Concurrent support reviews accepted the same revision")
            if sql("SELECT count(*) FROM finance.journal_entries;", "refund_check") != entries_before:
                raise RuntimeError("Support review changed the financial ledger")

            # A source change committed while the review waits must invalidate its evidence.
            with ThreadPoolExecutor(max_workers=1) as pool:
                writer = pool.submit(sql, "BEGIN; SET LOCAL application_name='bthwani-review-evidence'; "
                                     "SELECT id FROM commerce.orders WHERE id=900101 FOR UPDATE; "
                                     "UPDATE commerce.return_inspections SET condition='inconclusive' "
                                     "WHERE order_id=900101 AND item_id=900101; SELECT pg_sleep(1.5); COMMIT;",
                                     "refund_check")
                deadline = time.monotonic() + 10
                while sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name="
                          "'bthwani-review-evidence' AND wait_event='PgSleep');", "refund_check") != "t":
                    if writer.done():
                        writer.result()
                        raise RuntimeError("Evidence writer did not retain its lock")
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Evidence writer did not acquire its lock")
                    time.sleep(0.02)
                stale = review_request(414, 2)
                writer.result()
                if stale != "409":
                    raise RuntimeError("Review accepted evidence changed by a concurrent source writer")

            dump = run(["docker", "exec", container, "pg_dump", "-U", "postgres", "-d", "stores", "-Fc"],
                       capture_output=True).stdout
            sql("CREATE DATABASE restored;")
            run(["docker", "exec", "-i", container, "pg_restore", "--exit-on-error", "-U", "postgres", "-d", "restored"],
                input=dump, capture_output=True)
            if fingerprint("restored") != before:
                raise RuntimeError("Restored data does not match the migrated database")
            privileges("restored")
            print(f"PASS isolated fresh migration 1–{versions[-1]}, {checked_routines} validated routines, repeat, "
                  "city hours, refunds, site publishing, offer alerts, preferences, coupon limits and cancellation, concurrent retries, "
                  "evidence, data, privileges and restore")


if __name__ == "__main__":
    main()
