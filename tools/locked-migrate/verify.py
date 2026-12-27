"""Native Goose session lock and interruption test; disposable database only."""
import hashlib
import json
import os
import pathlib
import re
import secrets
import shutil
import subprocess as sp
import tempfile
import time
from category_icon_concurrency import verify as verify_category_icon_concurrency
from categorized_product_concurrency import verify as verify_categorized_product_concurrency
from enterprise_service_retirement import verify as verify_enterprise_service_retirement
from financial_policy_concurrency import verify as verify_financial_policy_concurrency
from merchant_coupon_refund_concurrency import verify as verify_merchant_coupon_refund_concurrency
from measured_order_concurrency import verify as verify_measured_order_concurrency
from measured_procurement_concurrency import verify as verify_measured_procurement_concurrency
from shopping_replay_concurrency import verify as verify_shopping_replay_concurrency
from shopping_purchase_concurrency import verify as verify_shopping_purchase_concurrency
from shopping_destination_concurrency import verify as verify_shopping_destination_concurrency
from shopping_hub_concurrency import verify as verify_shopping_hub_concurrency
from shopping_vehicle_policy_concurrency import verify as verify_shopping_vehicle_policy_concurrency
from shopping_group_concurrency import verify as verify_shopping_group_concurrency
from mixed_order_payment_concurrency import verify as verify_mixed_order_payment_concurrency
from order_payment_terms_concurrency import verify as verify_order_payment_terms_concurrency
from fulfillment_actor_lock_order import verify as verify_fulfillment_actor_lock_order
from replenishment_concurrency import verify as verify_replenishment_concurrency
from shipment_unit_concurrency import verify as verify_shipment_unit_concurrency
from catalogue_import_concurrency import verify as verify_catalogue_import_concurrency
from bundle_recipe_concurrency import verify as verify_bundle_recipe_concurrency, verify_publication, verify_assembly, verify_assembly_checkout

P=pathlib.Path(__file__).resolve().parent
SOURCE=P.parent.parent/"backend/database/migrations"
TOOL=P/"locked-migrate"
IMAGE="postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
name="bthwani-locked-migration-"+secrets.token_hex(5)
password=secrets.token_hex(24)
owned=False
volumes=[]
children=[]
checks=0
def check(label,condition):
    global checks
    if not condition:raise AssertionError(label)
    checks+=1
    print("PASS",label,flush=True)
def cmd(*args,timeout=30):
    r=sp.run(args,capture_output=True,text=True,timeout=timeout)
    if r.returncode:raise RuntimeError(f"{args[0]} failed: {r.returncode}: {r.stderr[-1200:]}")
    return r.stdout.strip()
def sql(query):
    return cmd("docker","exec",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores","-At","-c",query)
def wait(fn,seconds=25):
    deadline=time.monotonic()+seconds
    while time.monotonic()<deadline:
        try:
            if fn():return
        except (RuntimeError,sp.TimeoutExpired):pass
        time.sleep(.15)
    raise RuntimeError("readback timeout")
def start(migrations,target=None):
    args=[str(TOOL),str(migrations),"up"]
    if target is not None:args.append(str(target))
    proc=sp.Popen(args,env=env,stdout=sp.PIPE,stderr=sp.PIPE,text=True)
    children.append(proc)
    return proc
def finish(proc):
    out,err=proc.communicate(timeout=100)
    return proc.returncode,out,err
def version():
    return sql("SELECT max(version_id) FROM public.goose_db_version WHERE is_applied")
def locked():
    return sql("SELECT count(*) FROM pg_locks WHERE locktype='advisory' AND granted AND database=(SELECT oid FROM pg_database WHERE datname='stores') AND classid=0 AND objid=4097083626 AND objsubid=1")
def sleeping():
    return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND state='active' AND wait_event='PgSleep' AND query LIKE '%pg_sleep%'")
try:
    cmd("docker","run","-d","--name",name,"-p","127.0.0.1::5432","-e","POSTGRES_PASSWORD="+password,"-e","POSTGRES_DB=stores",IMAGE)
    owned=True
    import json
    inspected=json.loads(cmd("docker","inspect",name))[0]
    volumes=[m["Name"] for m in inspected["Mounts"] if m["Type"]=="volume"]
    wait(lambda:cmd("docker","exec",name,"pg_isready","-h","127.0.0.1","-U","postgres","-d","stores"),seconds=60)
    port=int(cmd("docker","port",name,"5432/tcp").removeprefix("127.0.0.1:"))
    # The same synthetic prerequisite as verify_dev.py; this is not a new role-separation experiment.
    sql("CREATE ROLE scope_runtime LOGIN PASSWORD '"+secrets.token_hex(24)+"'")

    env={**os.environ,"BTHWANI_MIGRATION_DSN":f"postgres://postgres:{password}@127.0.0.1:{port}/stores?sslmode=disable"}
    baseline={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in SOURCE.glob("*.sql")}
    with tempfile.TemporaryDirectory(prefix="locked-migration-") as td:
        migrations=pathlib.Path(td)
        for p in SOURCE.glob("*.sql"):shutil.copy2(p,migrations/p.name)
        result=finish(start(migrations,2))
        if result[0]:
            print("Migration diagnostic",re.sub(r"[0-9a-f]{24,}","[redacted]",result[2])[-1200:],flush=True)
        else:
            print("Migration output",result[1].strip(),"version",version(),flush=True)
        check("native locked Goose applies original migrations through v2",result[0]==0 and version()=="2")
        sql("INSERT INTO scope_probe.stores VALUES (30,'')")
        result=finish(start(migrations,3))
        check("native locked Goose rejects invalid existing row",result[0]!=0 and "store_name_nonempty" in result[2])
        check("failed v3 rolled back and lock released",version()=="2" and locked()=="0" and sql("SELECT count(*) FROM scope_probe.stores WHERE id=30 AND name=''")=="1")
        sql("UPDATE scope_probe.stores SET name='Synthetic corrected store' WHERE id=30")
        result=finish(start(migrations,3))
        check("corrected data reaches v3",result[0]==0 and version()=="3" and "MIGRATION_APPLIED_COUNT 1" in result[1])
        result=finish(start(migrations,4))
        check("upgrade to v4 preserves unowned Stores",result[0]==0 and version()=="4" and sql("SELECT count(*) FROM scope_probe.stores WHERE id=30")=="1" and sql("SELECT count(*) FROM merchants.store_owners")=="0")
        result=finish(start(migrations,5))
        check("upgrade to v5 does not grant direct Store writes",result[0]==0 and version()=="5" and sql("SELECT NOT has_table_privilege('scope_runtime','scope_probe.stores','INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,6))
        check("v6 preserves runtime privilege separation",result[0]==0 and version()=="6" and sql("SELECT NOT has_table_privilege('scope_runtime','merchants.store_drafts','INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,15))
        check("pre-expiry schema applies",result[0]==0 and version()=="15")
        sql("""INSERT INTO scope_probe.people VALUES (91),(92);
            INSERT INTO scope_probe.identity_links VALUES (gen_random_uuid(),91);
            INSERT INTO merchants.merchants VALUES (92,92,'active');
            INSERT INTO merchants.store_owners VALUES (30,92);
            INSERT INTO commerce.orders (id,request_id,customer_person_id,store_id,status,currency,total_minor,revision)
            VALUES (91,gen_random_uuid(),91,30,'ready','YER',500,4);
            INSERT INTO fulfillment.deliveries (order_id,stage) VALUES (91,'offered');
            INSERT INTO fulfillment.events VALUES (91,4,91,'request',now()-interval '1 hour')""")
        result=finish(start(migrations,16))
        check("offer upgrade preserves original deadline",result[0]==0 and sql("SELECT d.offer_expires_at=e.recorded_at+interval '5 minutes' FROM fulfillment.deliveries d JOIN fulfillment.events e USING(order_id) WHERE d.order_id=91")=="t")
        check("customer can withdraw an expired unclaimed offer",sql("SELECT delivery_status FROM commerce.customer_orders WHERE id=91")=="expired" and sql("SELECT fulfillment.act(provider_subject,91,4,'withdraw',NULL) FROM scope_probe.identity_links WHERE person_id=91")=="5")
        sql("""DELETE FROM fulfillment.events WHERE order_id=91;
            DELETE FROM fulfillment.deliveries WHERE order_id=91;
            DELETE FROM commerce.orders WHERE id=91;
            DELETE FROM merchants.store_owners WHERE store_id=30;
            DELETE FROM merchants.merchants WHERE id=92;
            DELETE FROM scope_probe.identity_links WHERE person_id=91;
            DELETE FROM scope_probe.people WHERE id IN (91,92)""")
        result=finish(start(migrations,21))
        check("existing v21 reached before domain ownership upgrade",result[0]==0 and version()=="21")
        sql("INSERT INTO scope_probe.people VALUES (7001); INSERT INTO scope_probe.identity_links VALUES ('11111111-1111-4111-8111-111111117001',7001); INSERT INTO scope_probe.grants VALUES (7001,30,NULL)")
        old_tables=("scope_probe.people","scope_probe.identity_links","scope_probe.stores","scope_probe.grants")
        new_tables=("identity.people","identity.identity_links","merchants.stores","identity.store_access_grants")
        def table_state(tables):
            # Relation identity, exact rows, ACLs, constraints and triggers must survive relocation.
            return [sql("SELECT jsonb_build_object('oid',c.oid,'owner',c.relowner,'acl',c.relacl,'rows',(SELECT jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)::text) FROM "+t+" x),'constraints',(SELECT jsonb_agg(oid ORDER BY oid) FROM pg_constraint WHERE conrelid=c.oid),'triggers',(SELECT jsonb_agg(oid ORDER BY oid) FROM pg_trigger WHERE tgrelid=c.oid)) FROM pg_class c WHERE c.oid='"+t+"'::regclass") for t in tables]
        before_tables=table_state(old_tables)
        function_metadata="SELECT jsonb_agg(jsonb_build_array(p.oid,p.proowner,p.proacl,p.prosecdef,p.proconfig) ORDER BY p.oid) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('identity','merchants','operators','catalog','commerce','finance','fulfillment')"
        before_functions=sql(function_metadata)
        result=finish(start(migrations,22))
        check("domain ownership upgrade preserves table identity, all rows, ACLs, constraints and triggers",result[0]==0 and version()=="22" and table_state(new_tables)==before_tables)
        check("domain ownership upgrade preserves function identity, ACLs and execution settings",sql(function_metadata)==before_functions)
        check("no obsolete schema or function body reference remains",sql("SELECT NOT EXISTS(SELECT FROM pg_namespace WHERE nspname='scope_probe') AND NOT EXISTS(SELECT FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('identity','merchants','operators','catalog','commerce','finance','fulfillment') AND p.prosrc LIKE '%scope_probe.%')")=="t")
        check("runtime direct write restrictions preserved",all(sql("SELECT NOT has_table_privilege('scope_runtime','"+t+"','INSERT,UPDATE,DELETE')")=="t" for t in new_tables))
        latest=int(version())
        check("remaining migrations preserve operator privilege separation",result[0]==0 and latest>=7 and sql("SELECT NOT has_table_privilege('scope_runtime','operators.operators','INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/order_release.sql").open() as fixture:
            release = sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],
                   stdin=fixture,timeout=30)
        check("order release preserves stock, escrow and retry invariants",release.returncode == 0)
        with (SOURCE.parent/"tests/settlement_legacy.sql").open() as fixture:
            legacy=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("legacy v22 settlement made by original commands",legacy.returncode==0 and sql("SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_settle'")=="1")
        def financial_state():
            return [sql("SELECT jsonb_agg(to_jsonb(x) - 'settled_commission_bps' ORDER BY id) FROM finance."+table+" x") for table in ("journal_entries","postings","accounts")]
        original_finance=financial_state()
        result=finish(start(migrations,23))
        check("v23 preserves historical ledger and does not invent settlement rates",result[0]==0 and version()=="23" and financial_state()==original_finance and sql("SELECT count(*) FROM finance.journal_entries WHERE settled_commission_bps IS NOT NULL")=="0")
        oid=sql("SELECT id FROM commerce.orders WHERE request_id='81010000-0000-4000-8000-000000000001'")
        sql("BEGIN; SET LOCAL ROLE scope_runtime; DO $$ BEGIN ASSERT finance.settle_completed_order(lpad('8102',32,'0')::uuid,8101,"+oid+",500)=-1; ASSERT finance.settle_order_by_policy(lpad('8103',32,'0')::uuid,"+oid+")=-1; END $$; COMMIT;")
        check("unknown legacy settlement input conflicts without a duplicate effect",financial_state()==original_finance)
        with (SOURCE.parent/"tests/order_terms_legacy.sql").open() as fixture:
            legacy_orders=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("legacy v23 open and known settled orders created",legacy_orders.returncode==0)
        before_orders=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")
        original_finance=financial_state()
        result=finish(start(migrations,24))
        check("v24 preserves orders and ledger without backfilled terms",result[0]==0 and version()=="24" and financial_state()==original_finance and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")==before_orders and sql("SELECT count(*) FROM finance.order_commission_terms")=="0")
        held=sql("SELECT id FROM commerce.orders WHERE request_id='81010000-0000-4000-8000-000000000002'")
        pending=sql("SELECT id FROM commerce.orders WHERE request_id='81010000-0000-4000-8000-000000000003'")
        settled=sql("SELECT id FROM commerce.orders WHERE request_id='81010000-0000-4000-8000-000000000004'")
        check("unknown held obligation remains visible with null rate",sql("SELECT commission_bps IS NULL FROM finance.operator_unsettled_orders WHERE order_id="+held)=="t")
        sql("BEGIN; SET LOCAL ROLE scope_runtime; DO $$ DECLARE receipt bigint; BEGIN ASSERT NOT has_function_privilege('finance.capture_preview_order_terms(bigint)','EXECUTE'); ASSERT NOT has_table_privilege('finance.order_commission_terms','INSERT,UPDATE,DELETE'); ASSERT finance.settle_completed_order(lpad('8102',32,'0')::uuid,8101,"+held+",500)=-1; ASSERT finance.settle_order_by_policy(lpad('8103',32,'0')::uuid,"+held+")=-1; ASSERT finance.hold_order_payment(lpad('8101',32,'0')::uuid,"+pending+",gen_random_uuid())=-1; receipt:=finance.settle_order_by_policy(lpad('8103',32,'0')::uuid,"+settled+"); ASSERT receipt>0; ASSERT finance.settle_completed_order(lpad('8102',32,'0')::uuid,8101,"+settled+",500)=receipt; END $$; COMMIT;")
        check("unbound new financial effects blocked and known settlement replay preserved",financial_state()==original_finance)
        sql("BEGIN; SET LOCAL ROLE scope_runtime; DO $$ BEGIN ASSERT commerce.cancel_customer_order(lpad('8101',32,'0')::uuid,"+pending+",1)=2; END $$; COMMIT;")
        check("legacy unbound order cancellation remains available",sql("SELECT status FROM commerce.orders WHERE id="+pending)=="cancelled" and financial_state()==original_finance)
        sql("BEGIN; SET LOCAL ROLE scope_runtime; DO $$ BEGIN ASSERT commerce.create_order(lpad('8101',32,'0')::uuid,8101,'82010000-0000-4000-8000-000000000005',ARRAY[8101]::bigint[],ARRAY[1])>0; END $$; COMMIT;")
        check("v24 order carries captured preview terms before upgrade",sql("SELECT count(*) FROM finance.order_commission_terms")=="1")
        prior_orders=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")
        prior_terms=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id) FROM finance.order_commission_terms x")
        prior_finance=financial_state()
        result=finish(start(migrations,25))
        check("v25 preserves prior obligations without synthetic agreement activation",result[0]==0 and version()=="25" and financial_state()==prior_finance and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")==prior_orders and sql("SELECT jsonb_agg(to_jsonb(x)-'agreement_version_id' ORDER BY order_id) FROM finance.order_commission_terms x")==prior_terms and sql("SELECT count(*) FROM finance.store_agreement_versions")=="0")
        with (SOURCE.parent/"tests/versioned_commission_terms.sql").open() as fixture:
            agreement=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("versioned agreement selection, consent and review prerequisites, interval exclusion, rollback and real settlement",agreement.returncode==0)
        check("agreement fixture rolled back with prior ledger and obligations intact",financial_state()==prior_finance and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")==prior_orders and sql("SELECT count(*) FROM finance.store_agreement_versions")=="0")
        # Two reviewed synthetic versions contend for the same Store/currency interval.
        # Neither actor receives real agreement authority.
        sql("""INSERT INTO finance.store_agreement_versions
            (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
            SELECT lpad(i::text,32,'0')::uuid,8101,'YER',i-8300,'order_total','platform','wallet','truncate_minor',
              tstzrange('2030-01-01 00:00:00+00','2030-02-01 00:00:00+00','[)'),'synthetic_preview'
            FROM generate_series(8301,8302) i;
            INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
              SELECT id,8102,gen_random_uuid() FROM finance.store_agreement_versions;
            INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
              SELECT version_id,person_id,8103,gen_random_uuid() FROM finance.agreement_consents;""")
        def activate_fixture(i, pause=False):
            query=("BEGIN; INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref) "
                   "SELECT id,store_id,currency,effective,8103,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=lpad('"+str(i)+"',32,'0')::uuid; "
                   + ("SELECT pg_sleep(4); " if pause else "")+"COMMIT;")
            proc=sp.Popen(["docker","exec",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose","-U","postgres","-d","stores","-c",query],
                          stdout=sp.PIPE,stderr=sp.PIPE,text=True)
            children.append(proc)
            return proc
        activation1=activate_fixture(8301,True)
        wait(lambda:sleeping()=="1")
        activation2=activate_fixture(8302)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND state='active' AND wait_event_type='Lock' AND query LIKE '%INSERT INTO finance.agreement_activations%'")=="1")
        check("concurrent agreement activation waits on the same interval",activation1.poll() is None and activation2.poll() is None)
        a1,a2=finish(activation1),finish(activation2)
        check("concurrent overlapping activation commits exactly one version",a1[0]==0 and a2[0]!=0 and "23P01" in a2[2] and sql("SELECT count(*) FROM finance.agreement_activations")=="1")
        prior_versions=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM finance.store_agreement_versions x")
        prior_activations=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY version_id) FROM finance.agreement_activations x")
        prior_consents=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY version_id) FROM finance.agreement_consents x")
        result=finish(start(migrations,26))
        check("v26 preserves existing agreement evidence",result[0]==0 and version()=="26" and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM finance.store_agreement_versions x")==prior_versions and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY version_id) FROM finance.agreement_activations x")==prior_activations and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY version_id) FROM finance.agreement_consents x")==prior_consents)
        sql("""INSERT INTO finance.store_agreement_versions
          (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
          VALUES(lpad('8303',32,'0')::uuid,8101,'YER',0,'order_total','platform','wallet','truncate_minor',
                 tstzrange(now(),now()+interval '1 hour','[)'),'synthetic_preview');""")
        def consent_fixture(pause=False):
            query=("BEGIN; SET LOCAL ROLE scope_runtime; SELECT finance.consent_merchant_agreement_version(lpad('8102',32,'0')::uuid,8101,lpad('8303',32,'0')::uuid); "
                   + ("SELECT pg_sleep(4); " if pause else "")+"COMMIT;")
            proc=sp.Popen(["docker","exec",name,"psql","-XAtq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores","-c",query],
                          stdout=sp.PIPE,stderr=sp.PIPE,text=True)
            children.append(proc)
            return proc
        consent1=consent_fixture(True)
        wait(lambda:sleeping()=="1")
        consent2=consent_fixture()
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND state='active' AND wait_event_type='Lock' AND query LIKE '%SELECT finance.consent_merchant_agreement_version%'")=="1")
        c1,c2=finish(consent1),finish(consent2)
        check("concurrent identical consent returns one durable receipt",c1[0]==c2[0]==0 and c1[1].strip()==c2[1].strip() and len(c1[1].strip())==36 and sql("SELECT count(*) FROM finance.agreement_consents WHERE version_id=lpad('8303',32,'0')::uuid")=="1")
        check("consent does not grant review or activation",sql("SELECT count(*) FROM finance.agreement_reviews WHERE version_id=lpad('8303',32,'0')::uuid")=="0" and sql("SELECT count(*) FROM finance.agreement_activations WHERE version_id=lpad('8303',32,'0')::uuid")=="0")
        # Upgrade an actual nonempty v26 database, including prior order/ledger
        # obligations. Quantity is carried forward exactly; no historical stock is invented.
        old_offers=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM catalog.store_items x")
        old_orders=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")
        old_lines=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,item_id) FROM commerce.order_items x")
        old_terms=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id) FROM finance.order_commission_terms x")
        old_finance=financial_state()
        result=finish(start(migrations,27))
        if result[0]: print("Inventory migration diagnostic",result[2][-2000:],flush=True)
        check("v27 moves the available quantity and preserves every offer field",result[0]==0 and version()=="27" and sql("SELECT jsonb_agg(to_jsonb(i)||jsonb_build_object('stock_qty',s.available_qty) ORDER BY i.id) FROM catalog.store_items i JOIN inventory.stock s ON s.offer_id=i.id")==old_offers)
        check("v27 preserves existing orders, snapshots, captured terms and ledger",sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")==old_orders and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,item_id) FROM commerce.order_items x")==old_lines and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id) FROM finance.order_commission_terms x")==old_terms and financial_state()==old_finance)
        check("stock authority has no duplicate writable catalogue quantity",sql("SELECT NOT EXISTS(SELECT FROM information_schema.columns WHERE table_schema='catalog' AND table_name='store_items' AND column_name='stock_qty') AND (SELECT count(*) FROM inventory.stock)=(SELECT count(*) FROM catalog.store_items)")=="t")
        check("runtime cannot mutate authoritative inventory or call its private operations",sql("SELECT NOT has_table_privilege('scope_runtime','inventory.stock','INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','inventory.initialize_available(bigint,integer)','EXECUTE') AND NOT has_function_privilege('scope_runtime','inventory.set_available(bigint,integer)','EXECUTE') AND NOT has_function_privilege('scope_runtime','inventory.adjust_available(bigint,integer)','EXECUTE')")=="t")
        # The pre-upgrade pending order must release the same stock once.
        pending_upgrade=sql("SELECT id FROM commerce.orders WHERE request_id='82010000-0000-4000-8000-000000000005' AND status='pending'")
        assert pending_upgrade.isdigit()
        quantity_before=int(sql("SELECT available_qty FROM inventory.stock WHERE offer_id=8101"))
        revision_before=int(sql("SELECT revision FROM catalog.store_items WHERE id=8101"))
        sql("BEGIN; SET LOCAL ROLE scope_runtime; DO $$ BEGIN ASSERT commerce.cancel_customer_order(lpad('8101',32,'0')::uuid,"+pending_upgrade+",1)=2; ASSERT commerce.cancel_customer_order(lpad('8101',32,'0')::uuid,"+pending_upgrade+",1)=2; END $$; COMMIT;")
        check("pre-upgrade pending order releases authoritative stock once on retry",sql("SELECT status FROM commerce.orders WHERE id="+pending_upgrade)=="cancelled" and int(sql("SELECT available_qty FROM inventory.stock WHERE offer_id=8101"))==quantity_before+1 and int(sql("SELECT revision FROM catalog.store_items WHERE id=8101"))==revision_before+1 and financial_state()==old_finance)
        repeat=finish(start(migrations,27))
        check("v27 repeated migration is a no-op",repeat[0]==0 and "MIGRATION_APPLIED_COUNT 0" in repeat[1])
        # Preserve the exact v27 offer title, fields, stock and order history.
        old_offer_data=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM catalog.store_items x")
        old_stock=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY offer_id) FROM inventory.stock x")
        old_order_data=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")
        old_line_data=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,item_id) FROM commerce.order_items x")
        result=finish(start(migrations,28))
        if result[0]: print("Private product migration diagnostic",result[2][-2000:],flush=True)
        check("v28 preserves all offer fields through canonical private product title",result[0]==0 and version()=="28" and sql("SELECT jsonb_agg((to_jsonb(i)-'sku_id')||jsonb_build_object('title',p.title) ORDER BY i.id) FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.products p ON p.id=v.product_id")==old_offer_data)
        check("v28 preserves stock, order snapshots, terms and financial effects",sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY offer_id) FROM inventory.stock x")==old_stock and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")==old_order_data and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,item_id) FROM commerce.order_items x")==old_line_data and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id) FROM finance.order_commission_terms x")==old_terms and financial_state()==old_finance)
        check("v28 creates one private identity chain per offer without duplicate title",sql("SELECT (SELECT count(*) FROM catalog.products)=(SELECT count(*) FROM catalog.store_items) AND (SELECT count(*) FROM catalog.variants)=(SELECT count(*) FROM catalog.store_items) AND (SELECT count(*) FROM catalog.store_skus)=(SELECT count(*) FROM catalog.store_items) AND NOT EXISTS(SELECT FROM information_schema.columns WHERE table_schema='catalog' AND table_name='store_items' AND column_name='title')")=="t")
        check("v28 private identity writes are not directly available to runtime",sql("SELECT NOT has_table_privilege('scope_runtime','catalog.products','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','catalog.variants','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','catalog.store_skus','INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','catalog.initialize_private_sku(bigint,text)','EXECUTE') AND NOT has_function_privilege('scope_runtime','catalog.rename_private_product(uuid,bigint,text)','EXECUTE')")=="t")
        identities=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM catalog.store_items x")
        repeat=finish(start(migrations,28))
        check("v28 repeat preserves all allocated identities",repeat[0]==0 and "MIGRATION_APPLIED_COUNT 0" in repeat[1] and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM catalog.store_items x")==identities)
        old_offer_data=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM catalog.store_items x")
        old_stock=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY offer_id) FROM inventory.stock x")
        old_line_data=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,item_id) FROM commerce.order_items x")
        result=finish(start(migrations,29))
        if result[0]: print("Shared stock migration diagnostic",result[2][-2000:],flush=True)
        check("v29 preserves offer identity and every legacy balance without merging",result[0]==0 and version()=="29" and sql("SELECT jsonb_agg(to_jsonb(x)-'stock_id' ORDER BY id) FROM catalog.store_items x")==old_offer_data and sql("SELECT jsonb_agg(jsonb_build_object('offer_id',i.id,'available_qty',s.available_qty) ORDER BY i.id) FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id")==old_stock)
        check("v29 binds historical order lines to stock without changing snapshots or financial effects",sql("SELECT jsonb_agg(to_jsonb(x)-'stock_id' ORDER BY order_id,item_id) FROM commerce.order_items x")==old_line_data and sql("SELECT NOT EXISTS(SELECT FROM commerce.order_items oi JOIN catalog.store_items i ON i.id=oi.item_id WHERE oi.stock_id<>i.stock_id)")=="t" and financial_state()==old_finance and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id) FROM finance.order_commission_terms x")==old_terms)
        check("v29 runtime cannot call private stock operations or release",sql("SELECT NOT has_table_privilege('scope_runtime','inventory.stock','INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','inventory.initialize_available(uuid,text,integer)','EXECUTE') AND NOT has_function_privilege('scope_runtime','inventory.set_available(uuid,integer)','EXECUTE') AND NOT has_function_privilege('scope_runtime','inventory.adjust_available(uuid,integer)','EXECUTE') AND NOT has_function_privilege('scope_runtime','commerce.restore_order_stock(bigint)','EXECUTE')")=="t")
        identities=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")
        repeat=finish(start(migrations,29))
        check("v29 repeat preserves allocated stock identities",repeat[0]==0 and "MIGRATION_APPLIED_COUNT 0" in repeat[1] and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")==identities)
        # Create a real pending v29 order in a currency with no scheduled
        # agreement, so v30 must recover an actual outstanding obligation.
        stock_offer=sql("SELECT catalog.create_item(lpad('8102',32,'0')::uuid,8101,gen_random_uuid(),'Legacy pending stock fixture','piece',100,'USD',5,true)")
        assert int(stock_offer)>0
        legacy_pending=sql("SELECT commerce.create_order(lpad('8101',32,'0')::uuid,8101,gen_random_uuid(),ARRAY["+stock_offer+"]::bigint[],ARRAY[2])")
        assert int(legacy_pending)>0
        before_stock=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")
        before_lines=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,item_id) FROM commerce.order_items x")
        before_orders=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")
        before_terms=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id) FROM finance.order_commission_terms x")
        before_finance=financial_state()
        # A mismatched historical held unit must stop the entire migration,
        # not invent a conversion or silently release an obligation.
        sql("UPDATE commerce.order_items SET unit='mismatched legacy unit' WHERE order_id="+legacy_pending)
        result=finish(start(migrations,30))
        check("v30 rejects unresolved held-unit mismatch atomically",result[0]!=0 and "explicit unit reconciliation" in result[2] and version()=="29" and sql("SELECT to_regclass('inventory.reservations') IS NULL AND to_regclass('inventory.movements') IS NULL")=="t" and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")==before_stock)
        sql("UPDATE commerce.order_items SET unit='piece' WHERE order_id="+legacy_pending)
        result=finish(start(migrations,30))
        if result[0]: print("Stock lifecycle migration diagnostic",result[2][-2000:],flush=True)
        check("v30 preserves exact existing stock, orders, snapshots and financial data",result[0]==0 and version()=="30" and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")==before_stock and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,item_id) FROM commerce.order_items x")==before_lines and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM commerce.orders x")==before_orders and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id) FROM finance.order_commission_terms x")==before_terms and financial_state()==before_finance)
        check("v30 baseline preserves known obligations without inventing historical movements",sql("SELECT state||':'||quantity||':'||origin FROM inventory.reservations WHERE order_id="+legacy_pending)=="held:2:legacy_snapshot" and sql("SELECT (SELECT count(*) FROM inventory.movements)=(SELECT count(*) FROM inventory.stock) AND NOT EXISTS(SELECT FROM inventory.movements WHERE kind<>'opening' OR origin<>'legacy_baseline' OR order_id IS NOT NULL)")=="t")
        sql("BEGIN; SET LOCAL ROLE scope_runtime; DO $$ BEGIN ASSERT commerce.cancel_customer_order(lpad('8101',32,'0')::uuid,"+legacy_pending+",1)=2; ASSERT commerce.cancel_customer_order(lpad('8101',32,'0')::uuid,"+legacy_pending+",1)=2; END $$; COMMIT;")
        check("migrated held reservation releases once against its real available baseline",sql("SELECT available_qty FROM inventory.stock s JOIN catalog.store_items i ON i.stock_id=s.id WHERE i.id="+stock_offer)=="5" and sql("SELECT state FROM inventory.reservations WHERE order_id="+legacy_pending)=="released" and sql("SELECT count(*) FROM inventory.movements WHERE order_id="+legacy_pending+" AND kind='release' AND available_before=3 AND available_after=5")=="1")
        check("v30 runtime cannot directly mutate or invoke private inventory lifecycle",sql("SELECT NOT has_table_privilege('scope_runtime','inventory.reservations','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','inventory.movements','INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','inventory.reserve(bigint,uuid,text,integer)','EXECUTE') AND NOT has_function_privilege('scope_runtime','inventory.finish_reservation(bigint,uuid,text)','EXECUTE') AND NOT has_function_privilege('scope_runtime','inventory.recount_available(uuid,text,integer)','EXECUTE') AND NOT has_function_privilege('scope_runtime','commerce.finish_order_stock(bigint,text)','EXECUTE')")=="t")
        movement_snapshot=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.movements x")
        repeat=finish(start(migrations,30))
        check("v30 repeated migration does not recreate opening balances or obligations",repeat[0]==0 and "MIGRATION_APPLIED_COUNT 0" in repeat[1] and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.movements x")==movement_snapshot)
        before_stock=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")
        before_reservations=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,stock_id) FROM inventory.reservations x")
        before_movements=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.movements x")
        result=finish(start(migrations,31))
        if result[0]:print("Inventory readback migration diagnostic",result[2][-2000:],flush=True)
        check("v31 adds read authority without changing any stock or obligation evidence",result[0]==0 and version()=="31" and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")==before_stock and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,stock_id) FROM inventory.reservations x")==before_reservations and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.movements x")==before_movements and financial_state()==before_finance)
        check("v31 authorized stock readback preserves legacy origin and scope",sql("SELECT (inventory.owner_stock_detail(lpad('8102',32,'0')::uuid,8101,"+stock_offer+")->>'availableQty')='5' AND (inventory.owner_stock_detail(lpad('8102',32,'0')::uuid,8101,"+stock_offer+")->>'heldQty')='0' AND inventory.owner_stock_detail(lpad('8101',32,'0')::uuid,8101,"+stock_offer+") IS NULL")=="t")
        check("v31 runtime has only scoped inventory read operation",sql("SELECT has_function_privilege('scope_runtime','inventory.owner_stock_detail(uuid,bigint,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','inventory.stock','SELECT,INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','inventory.reservations','SELECT,INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','inventory.movements','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,32))
        if result[0]:print("Shared offer command migration diagnostic",result[2][-2000:],flush=True)
        check("v32 adds command without changing stock or obligations",result[0]==0 and version()=="32" and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")==before_stock and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,stock_id) FROM inventory.reservations x")==before_reservations and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.movements x")==before_movements and financial_state()==before_finance)
        source_rev=sql("SELECT revision FROM catalog.store_items WHERE id="+stock_offer)
        shared_key="b3200000-0000-4000-8000-000000000111"
        shared_command="catalog.create_shared_offer(lpad('8102',32,'0')::uuid,8101,"+stock_offer+",'"+shared_key+"',"+source_rev+",201,'USD',false)"
        shared_offer=sql("SELECT "+shared_command)
        check("v32 creates one offer on the same stock and durable intent with no balance effect",int(shared_offer)>0 and shared_offer!=stock_offer and sql("SELECT "+shared_command)==shared_offer and sql("SELECT count(DISTINCT stock_id) FROM catalog.store_items WHERE id IN ("+stock_offer+","+shared_offer+")")=="1" and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")==before_stock and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.movements x")==before_movements)
        check("v32 intent receipt is private and cross-owner command denied",sql("SELECT NOT has_table_privilege('scope_runtime','catalog.shared_offer_intents','SELECT,INSERT,UPDATE,DELETE') AND catalog.create_shared_offer(lpad('8101',32,'0')::uuid,8101,"+stock_offer+",'"+shared_key+"',"+source_rev+",201,'USD',false)=0")=="t")
        before_items=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM catalog.store_items x")
        before_shared_intents=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY offer_id) FROM catalog.shared_offer_intents x")
        result=finish(start(migrations,33))
        if result[0]:print("Private creation receipt migration diagnostic",result[2][-2000:],flush=True)
        check("v33 leaves original catalogue stock obligations movements and finance unchanged",result[0]==0 and version()=="33" and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM catalog.store_items x")==before_items and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY offer_id) FROM catalog.shared_offer_intents x")==before_shared_intents and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")==before_stock and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id,stock_id) FROM inventory.reservations x")==before_reservations and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.movements x")==before_movements and financial_state()==before_finance)
        check("v33 does not fabricate legacy private receipts",sql("SELECT count(*) FROM catalog.private_offer_intents")=="0" and sql("SELECT catalog.owner_private_creation(lpad('8102',32,'0')::uuid,8101,(SELECT request_id FROM catalog.store_items WHERE id="+stock_offer+")) IS NULL")=="t")
        private_key="b3300000-0000-4000-8000-000000000111"
        private_command="catalog.create_item(lpad('8102',32,'0')::uuid,8101,'"+private_key+"','Immutable fixture','piece',102,'USD',7,true)"
        private_offer=sql("SELECT "+private_command)
        private_receipt=sql("SELECT catalog.owner_private_creation(lpad('8102',32,'0')::uuid,8101,'"+private_key+"')")
        check("v33 records one exact private creation receipt",int(private_offer)>0 and json.loads(private_receipt)=={'storeId':8101,'itemId':int(private_offer),'requestId':private_key,'title':'Immutable fixture','unit':'piece','priceMinor':102,'currency':'USD','stockQty':7,'available':True})
        sql("SELECT catalog.update_item(lpad('8102',32,'0')::uuid,8101,"+private_offer+",1,'Changed fixture','piece',105,'USD',3,false)")
        after_edit=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")
        after_moves=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.movements x")
        check("v33 original retry after edits creates no further stock or movement",sql("SELECT "+private_command)==private_offer and sql("SELECT catalog.owner_private_creation(lpad('8102',32,'0')::uuid,8101,'"+private_key+"')")==private_receipt and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.stock x")==after_edit and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM inventory.movements x")==after_moves)
        check("v33 rejects changed creation and denies foreign receipt",sql("SELECT "+private_command.replace("'Immutable fixture'","'Changed fixture'")+"=-1 AND catalog.owner_private_creation(lpad('8101',32,'0')::uuid,8101,'"+private_key+"') IS NULL AND NOT has_table_privilege('scope_runtime','catalog.private_offer_intents','SELECT,INSERT,UPDATE,DELETE')")=="t")
        # Qualify the forward-only widening without rewriting existing data.
        before_zero={table:sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t") for table in (
            'catalog.store_items','catalog.private_offer_intents','catalog.shared_offer_intents',
            'commerce.orders','commerce.order_items','inventory.stock','inventory.reservations','inventory.movements')}
        before_finance=financial_state()
        total_constraint="SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='commerce.orders'::regclass AND conname='orders_total_minor_check'"
        before_total=sql(total_constraint)
        result=finish(start(migrations,34))
        if result[0]:print("Zero price migration diagnostic",result[2][-2000:],flush=True)
        check("v34 preserves existing offer receipts orders stock and finance",result[0]==0 and version()=="34" and financial_state()==before_finance and all(sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t")==value for table,value in before_zero.items()))
        check("v34 retains shared command privileges and positive order totals",bool(before_total) and sql(total_constraint)==before_total and sql("SELECT has_function_privilege('scope_runtime','catalog.create_shared_offer(uuid,bigint,bigint,uuid,bigint,bigint,text,boolean)','EXECUTE') AND NOT has_table_privilege('scope_runtime','catalog.shared_offer_intents','SELECT,INSERT,UPDATE,DELETE')")=="t")
        zero_command="catalog.create_item(lpad('8102',32,'0')::uuid,8101,'b3400000-0000-4000-8000-000000000111','Explicit zero','piece',0,'USD',5,true)"
        zero_offer=sql("SELECT "+zero_command)
        check("v34 zero private price is durable and replayable",int(zero_offer)>0 and sql("SELECT "+zero_command)==zero_offer and sql("SELECT catalog.owner_private_creation(lpad('8102',32,'0')::uuid,8101,'b3400000-0000-4000-8000-000000000111')->>'priceMinor'")=="0")
        zero_shared="catalog.create_shared_offer(lpad('8102',32,'0')::uuid,8101,"+zero_offer+",'b3400000-0000-4000-8000-000000000112',1,0,'USD',false)"
        zero_alias=sql("SELECT "+zero_shared)
        check("v34 zero shared price preserves one stock and original intent",int(zero_alias)>0 and sql("SELECT "+zero_shared)==zero_alias and sql("SELECT price_minor FROM catalog.shared_offer_intents WHERE offer_id="+zero_alias)=="0" and sql("SELECT count(DISTINCT stock_id) FROM catalog.store_items WHERE id IN ("+zero_offer+","+zero_alias+")")=="1")
        check("v34 shared command still rejects missing and negative price",sql("SELECT "+zero_shared.replace(",1,0,'USD'",",1,NULL,'USD'")+"=-1 AND "+zero_shared.replace(",1,0,'USD'",",1,-1,'USD'")+"=-1")=="t")
        before_free={table:sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t") for table in before_zero}
        before_finance=financial_state()
        result=finish(start(migrations,35))
        if result[0]:print("No-payment migration diagnostic",result[2][-2000:],flush=True)
        check("v35 preserves every prior order stock receipt and financial effect",result[0]==0 and version()=="35" and financial_state()==before_finance and all(sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t")==value for table,value in before_free.items()))
        check("v35 existing positive orders preserve payment classification",sql("SELECT NOT EXISTS(SELECT FROM commerce.customer_orders WHERE total_minor>0 AND payment_status='not_required') AND has_function_privilege('scope_runtime','finance.hold_order_payment(uuid,bigint,uuid)','EXECUTE')")=="t")
        before_readback={table:sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t") for table in before_free}
        before_finance=financial_state()
        result=finish(start(migrations,36))
        if result[0]:print("Order request readback migration diagnostic",result[2][-2000:],flush=True)
        check("v36 adds only owner readback without rewriting orders, stock or money",result[0]==0 and version()=="36" and financial_state()==before_finance and all(sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t")==value for table,value in before_readback.items()))
        check("v36 owner lookup preserves historical request identity and rejects unrelated subject",sql("SELECT EXISTS(SELECT FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id) AND NOT EXISTS(SELECT FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id WHERE commerce.customer_order_request(l.provider_subject,o.request_id)<>o.id) AND NOT EXISTS(SELECT FROM commerce.orders o WHERE commerce.customer_order_request('00000000-0000-0000-0000-000000000000',o.request_id)<>0)")=="t")
        check("v36 readback grant does not permit base-table access",sql("SELECT has_function_privilege('scope_runtime','commerce.customer_order_request(uuid,uuid)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.orders','SELECT,INSERT,UPDATE,DELETE')")=="t")
        before_attempts={table:sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t") for table in before_readback}
        before_finance=financial_state()
        result=finish(start(migrations,37))
        if result[0]:print("Durable attempt migration diagnostic",result[2][-2000:],flush=True)
        check("v37 preserves historical orders stock and money without fabricating attempts",result[0]==0 and version()=="37" and financial_state()==before_finance and all(sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t")==value for table,value in before_attempts.items()) and sql("SELECT count(*) FROM commerce.checkout_attempts")=="0")
        check("v37 grants only scoped attempt functions, not base table",sql("SELECT has_function_privilege('scope_runtime','commerce.save_checkout_attempt(uuid,uuid,jsonb)','EXECUTE') AND has_function_privilege('scope_runtime','commerce.active_checkout_attempt(uuid)','EXECUTE') AND has_function_privilege('scope_runtime','commerce.close_checkout_attempt(uuid,uuid)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.checkout_attempts','SELECT,INSERT,UPDATE,DELETE')")=="t")
        before_availability={table:sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t") for table in before_attempts}
        before_finance=financial_state()
        result=finish(start(migrations,38))
        if result[0]:print("Store availability migration diagnostic",result[2][-2000:],flush=True)
        check("v38 preserves historical orders stock and money and backfills open store availability",result[0]==0 and version()=="38" and financial_state()==before_finance and all(sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t")==value for table,value in before_availability.items()) and sql("SELECT count(*) FROM merchants.stores s LEFT JOIN merchants.store_availability a ON a.store_id=s.id WHERE a.store_id IS NULL OR NOT a.accepting_orders OR a.pause_reason<>'' OR a.revision<>1")=="0")
        check("v38 grants only scoped availability view and function, not base table",sql("SELECT has_table_privilege('scope_runtime','merchants.owner_availability','SELECT') AND has_function_privilege('scope_runtime','merchants.set_store_availability(uuid,bigint,bigint,boolean,text)','EXECUTE') AND NOT has_table_privilege('scope_runtime','merchants.store_availability','SELECT,INSERT,UPDATE,DELETE')")=="t")
        before_methods={table:sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t") for table in before_availability}
        before_finance=financial_state()
        result=finish(start(migrations,39))
        if result[0]:print("Store service methods migration diagnostic",result[2][-2000:],flush=True)
        check("v39 preserves historical orders stock and money and enables pickup and delivery defaults",result[0]==0 and version()=="39" and financial_state()==before_finance and all(sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t")==value for table,value in before_methods.items()) and sql("SELECT count(*) FROM merchants.store_availability WHERE NOT pickup_enabled OR NOT delivery_enabled")=="0")
        check("v39 grants updated 7-arg set_store_availability and enforces at least one method",sql("SELECT has_function_privilege('scope_runtime','merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean)','EXECUTE') AND NOT has_table_privilege('scope_runtime','merchants.store_availability','SELECT,INSERT,UPDATE,DELETE') AND EXISTS(SELECT FROM pg_constraint WHERE conname='store_availability_service_method_check')")=="t")
        result=finish(start(migrations,40))
        check("v40 pickup guards preserve orders stock and money",result[0]==0 and version()=="40" and financial_state()==before_finance and all(sql("SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),'[]'::jsonb) FROM "+table+" t")==value for table,value in before_methods.items()))
        before_weekly_availability=sql("SELECT COALESCE(jsonb_agg(jsonb_build_array(store_id,accepting_orders,pause_reason,revision,updated_at,pickup_enabled,delivery_enabled) ORDER BY store_id),'[]'::jsonb) FROM merchants.store_availability")
        before_weekly_orders=sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM commerce.orders x")
        before_weekly_stock=sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM inventory.stock x")
        before_finance=financial_state()
        result=finish(start(migrations,41))
        if result[0]:print("Weekly Store hours migration diagnostic",result[2][-2000:],flush=True)
        check("v41 preserves existing availability, orders, inventory and ledger while defaulting schedules off",result[0]==0 and version()=="41" and financial_state()==before_finance and sql("SELECT COALESCE(jsonb_agg(jsonb_build_array(store_id,accepting_orders,pause_reason,revision,updated_at,pickup_enabled,delivery_enabled) ORDER BY store_id),'[]'::jsonb) FROM merchants.store_availability")==before_weekly_availability and sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM commerce.orders x")==before_weekly_orders and sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM inventory.stock x")==before_weekly_stock and sql("SELECT count(*) FROM merchants.store_availability WHERE schedule_enabled OR weekly_hours<>'[[],[],[],[],[],[],[]]'::jsonb")=="0")
        check("v41 validates bounded weekly intervals, overnight boundaries and overlap",sql("SELECT merchants.valid_weekly_hours('[ [ {\"opensAt\":\"22:00\",\"closesAt\":\"02:00\"} ], [ {\"opensAt\":\"02:00\",\"closesAt\":\"04:00\"} ], [], [], [], [], [] ]'::jsonb) AND merchants.valid_weekly_hours('[ [ {\"opensAt\":\"00:00\",\"closesAt\":\"24:00\"} ], [], [], [], [], [], [] ]'::jsonb) AND NOT merchants.valid_weekly_hours('[ [ {\"opensAt\":\"22:00\",\"closesAt\":\"02:00\"} ], [ {\"opensAt\":\"01:59\",\"closesAt\":\"04:00\"} ], [], [], [], [], [] ]'::jsonb) AND NOT merchants.valid_weekly_hours('[ [ {\"opensAt\":\"09:00\",\"closesAt\":\"12:00\"}, {\"opensAt\":\"11:59\",\"closesAt\":\"13:00\"} ], [], [], [], [], [], [] ]'::jsonb) AND NOT merchants.valid_weekly_hours('[ [ {\"opensAt\":\"09:00\",\"closesAt\":\"09:00\"} ], [], [], [], [], [], [] ]'::jsonb) AND NOT merchants.valid_weekly_hours('[ [ \"not a period\" ], [], [], [], [], [], [] ]'::jsonb) AND NOT merchants.valid_weekly_hours('[ [ {\"opensAt\":\"09:00\",\"closesAt\":\"10:00\",\"extra\":true} ], [], [], [], [], [], [] ]'::jsonb)")=="t")
        check("v41 scopes the availability and schedule functions without direct table or validator access",sql("SELECT has_function_privilege('scope_runtime','merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb)','EXECUTE') AND has_function_privilege('scope_runtime','merchants.store_schedule_open(bigint,timestamp with time zone)','EXECUTE') AND NOT has_function_privilege('scope_runtime','merchants.valid_weekly_hours(jsonb)','EXECUTE') AND has_table_privilege('scope_runtime','merchants.owner_availability','SELECT') AND NOT has_table_privilege('scope_runtime','merchants.store_availability','SELECT,INSERT,UPDATE,DELETE') AND NOT EXISTS(SELECT FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) acl WHERE p.oid='merchants.valid_weekly_hours(jsonb)'::regprocedure AND acl.grantee=0 AND acl.privilege_type='EXECUTE') AND (SELECT pronargdefaults=2 FROM pg_proc WHERE oid='merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb)'::regprocedure) AND EXISTS(SELECT FROM pg_timezone_names WHERE name='Asia/Aden')")=="t")
        before_closures=sql("SELECT COALESCE(jsonb_agg(jsonb_build_array(store_id,accepting_orders,pause_reason,revision,updated_at,pickup_enabled,delivery_enabled,schedule_enabled,weekly_hours) ORDER BY store_id),'[]'::jsonb) FROM merchants.store_availability")
        before_orders=sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM commerce.orders x")
        before_stock=sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM inventory.stock x")
        before_finance=financial_state()
        result=finish(start(migrations,42))
        if result[0]:print("Schedule closure migration diagnostic",result[2][-2000:],flush=True)
        check("v42 preserves weekly availability, orders, stock and ledger without inferred closure dates",result[0]==0 and version()=="42" and financial_state()==before_finance and sql("SELECT COALESCE(jsonb_agg(jsonb_build_array(store_id,accepting_orders,pause_reason,revision,updated_at,pickup_enabled,delivery_enabled,schedule_enabled,weekly_hours) ORDER BY store_id),'[]'::jsonb) FROM merchants.store_availability")==before_closures and sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM commerce.orders x")==before_orders and sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM inventory.stock x")==before_stock and sql("SELECT count(*) FROM merchants.store_schedule_closures")=="0")
        check("v42 accepts canonical leap dates and rejects invalid, duplicate and oversized closure lists",sql("SELECT merchants.valid_schedule_closure_dates('[\"2024-02-29\",\"2027-01-01\"]'::jsonb) AND merchants.valid_schedule_closure_dates('[]'::jsonb) AND NOT merchants.valid_schedule_closure_dates('[\"2027-02-29\"]'::jsonb) AND NOT merchants.valid_schedule_closure_dates('[\"2027-01-01\",\"2027-01-01\"]'::jsonb) AND NOT merchants.valid_schedule_closure_dates('[1]'::jsonb) AND NOT merchants.valid_schedule_closure_dates('[]'::jsonb || to_jsonb(array_fill('2027-01-01'::text,ARRAY[367])))")=='t')
        check("v42 grants scoped availability and schedule execution without closure table access",sql("SELECT has_function_privilege('scope_runtime','merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb)','EXECUTE') AND has_function_privilege('scope_runtime','merchants.store_schedule_open(bigint,timestamp with time zone)','EXECUTE') AND NOT has_function_privilege('scope_runtime','merchants.valid_schedule_closure_dates(jsonb)','EXECUTE') AND has_table_privilege('scope_runtime','merchants.owner_availability','SELECT') AND NOT has_table_privilege('scope_runtime','merchants.store_schedule_closures','SELECT,INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','merchants.store_availability','SELECT,INSERT,UPDATE,DELETE') AND (SELECT pronargdefaults=3 FROM pg_proc WHERE oid='merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb)'::regprocedure)")=="t")
        before_geography_orders=sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM commerce.orders x")
        before_geography_stock=sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM inventory.stock x")
        before_geography_finance=financial_state()
        result=finish(start(migrations,43))
        if result[0]:print("Service geography migration diagnostic",result[2][-2000:],flush=True)
        check("v43 adds an empty service geography catalog without changing orders stock or ledger",result[0]==0 and version()=="43" and before_geography_orders==sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM commerce.orders x") and before_geography_stock==sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM inventory.stock x") and before_geography_finance==financial_state() and sql("SELECT count(*) FROM geography.cities") == "0" and sql("SELECT count(*) FROM geography.service_areas") == "0")
        check("v43 scopes geography writes to verified operator functions and exposes catalog views",sql("SELECT has_table_privilege('scope_runtime','geography.operator_service_areas','SELECT') AND has_table_privilege('scope_runtime','geography.active_service_areas','SELECT') AND NOT has_table_privilege('scope_runtime','geography.cities','SELECT,INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','geography.service_areas','SELECT,INSERT,UPDATE,DELETE') AND has_function_privilege('scope_runtime','geography.create_city(uuid,text,text)','EXECUTE') AND has_function_privilege('scope_runtime','geography.update_city(uuid,bigint,bigint,text,text,boolean)','EXECUTE') AND has_function_privilege('scope_runtime','geography.create_service_area(uuid,bigint,text)','EXECUTE') AND has_function_privilege('scope_runtime','geography.update_service_area(uuid,bigint,bigint,text,boolean)','EXECUTE') AND NOT EXISTS(SELECT FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) acl WHERE p.oid='geography.create_city(uuid,text,text)'::regprocedure AND acl.grantee=0 AND acl.privilege_type='EXECUTE')") == "t")
        with (SOURCE.parent/"tests/service_geography.sql").open() as fixture:
            geography=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("operator geography create, update, replay, conflicts, deactivation and grants use real PostgreSQL",geography.returncode==0)
        check("synthetic geography fixture rolls back and catalog stays empty",sql("SELECT count(*) FROM geography.cities") == "0" and sql("SELECT count(*) FROM geography.service_areas") == "0")
        before_store_areas_avail=sql("SELECT COALESCE(jsonb_agg(jsonb_build_array(store_id,accepting_orders,pause_reason,revision,updated_at,pickup_enabled,delivery_enabled,schedule_enabled,weekly_hours) ORDER BY store_id),'[]'::jsonb) FROM merchants.store_availability")
        before_store_areas_orders=sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM commerce.orders x")
        before_store_areas_stock=sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM inventory.stock x")
        before_store_areas_finance=financial_state()
        result=finish(start(migrations,44))
        if result[0]:print("Store service areas migration diagnostic",result[2][-2000:],flush=True)
        check("v44 preserves availability, orders, stock and ledger without inferred store service areas",result[0]==0 and version()=="44" and before_store_areas_avail==sql("SELECT COALESCE(jsonb_agg(jsonb_build_array(store_id,accepting_orders,pause_reason,revision,updated_at,pickup_enabled,delivery_enabled,schedule_enabled,weekly_hours) ORDER BY store_id),'[]'::jsonb) FROM merchants.store_availability") and before_store_areas_orders==sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM commerce.orders x") and before_store_areas_stock==sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM inventory.stock x") and before_store_areas_finance==financial_state() and sql("SELECT count(*) FROM merchants.store_service_areas")=="0")
        check("v44 grants 11-arg set_store_availability and keeps store_service_areas scoped",sql("SELECT has_function_privilege('scope_runtime','merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb,bigint[])','EXECUTE') AND NOT has_function_privilege('scope_runtime','merchants.valid_service_area_ids(bigint[])','EXECUTE') AND has_table_privilege('scope_runtime','merchants.owner_availability','SELECT') AND has_table_privilege('scope_runtime','merchants.published_stores','SELECT') AND NOT has_table_privilege('scope_runtime','merchants.store_service_areas','SELECT,INSERT,UPDATE,DELETE') AND (SELECT pronargdefaults=4 FROM pg_proc WHERE oid='merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb,bigint[])'::regprocedure)")=="t")
        with (SOURCE.parent/"tests/store_service_areas.sql").open() as fixture:
            store_areas=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("store service area assignment, deactivation visibility, replay preservation and clearing use real PostgreSQL",store_areas.returncode==0)
        check("synthetic store service area fixture rolls back cleanly",sql("SELECT count(*) FROM merchants.store_service_areas")=="0" and sql("SELECT count(*) FROM geography.cities")=="0")
        before_handover_orders=sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM commerce.orders x")
        before_handover_stock=sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM inventory.stock x")
        before_handover_finance=financial_state()
        result=finish(start(migrations,45))
        if result[0]:print("Order handover and service area migration diagnostic",result[2][-2000:],flush=True)
        check("v45 preserves historical orders with null handover metadata, stock and ledger",result[0]==0 and version()=="45" and before_handover_orders==sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) - 'handover_method' - 'delivery_service_area_id' - 'delivery_city_name' - 'delivery_service_area_name' - 'delivery_address' - 'recipient_name' ORDER BY id),'[]'::jsonb) FROM commerce.orders x") and sql("SELECT count(*) FROM commerce.orders WHERE handover_method IS NOT NULL OR delivery_service_area_id IS NOT NULL")=="0" and before_handover_stock==sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM inventory.stock x") and before_handover_finance==financial_state())
        check("v45 grants 9-arg create_order with defaults and enforces delivery-field check constraint",sql("SELECT has_function_privilege('scope_runtime','commerce.create_order(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text)','EXECUTE') AND NOT EXISTS(SELECT FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) acl WHERE p.oid='commerce.create_order(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text)'::regprocedure AND acl.grantee=0 AND acl.privilege_type='EXECUTE') AND (SELECT pronargdefaults=4 FROM pg_proc WHERE oid='commerce.create_order(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text)'::regprocedure) AND EXISTS(SELECT FROM pg_constraint WHERE conname='orders_handover_delivery_fields_check')")=="t")
        def committed_order_state():
            return (sql("SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY id),'[]'::jsonb) FROM commerce.orders x"),
                    sql("SELECT COALESCE(jsonb_agg(to_jsonb(x)-ARRAY['parent_stock_id','branch_id','branch_store_id','catalog_stock_id'] ORDER BY id),'[]'::jsonb) FROM inventory.stock x"),
                    financial_state())
        before_policy=committed_order_state()
        result=finish(start(migrations,46))
        if result[0]:print("Committed handover migration diagnostic",result[2][-2000:],flush=True)
        check("v46 changes only transition policy and preserves all retained orders stock and ledger",result[0]==0 and version()=="46" and before_policy==committed_order_state())
        result=finish(start(migrations,47))
        if result[0]:print("Unassigned delivery release migration diagnostic",result[2][-2000:],flush=True)
        check("v47 preserves retained orders stock ledger and private cancellation boundary",result[0]==0 and version()=="47" and before_policy==committed_order_state() and sql("SELECT NOT has_function_privilege('scope_runtime','commerce.cancel_and_restock(uuid,bigint,bigint)','EXECUTE')")=="t")
        sql("INSERT INTO identity.people(id) VALUES (8898); INSERT INTO commerce.checkout_attempts(request_id,customer_person_id,reviewed_body) VALUES ('88980000-0000-4000-8000-000000000001',8898,jsonb_build_object('requestId','88980000-0000-4000-8000-000000000001','handoverMethod','pickup'))")
        attempt_snapshot="SELECT jsonb_agg(to_jsonb(a) ORDER BY request_id) FROM commerce.checkout_attempts a"
        before_rollback=sql(attempt_snapshot)
        result=finish(start(migrations,48))
        if result[0]:print("Attempt rollback projection diagnostic",result[2][-2000:],flush=True)
        check("v48 preserves retained attempt rows and keeps their base table private",result[0]==0 and version()=="48" and sql(attempt_snapshot)==before_rollback and sql("SELECT NOT has_table_privilege('scope_runtime','commerce.checkout_attempts','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,49))
        if result[0]:print("Geography replay diagnostic",result[2][-2000:],flush=True)
        check("v49 preserves retained orders stock ledger and attempts",result[0]==0 and version()=="49" and sql(attempt_snapshot)==before_rollback and before_policy==committed_order_state())
        result=finish(start(migrations,50))
        if result[0]:print("Cancellation revision migration diagnostic",result[2][-2000:],flush=True)
        check("v50 preserves retained orders stock ledger and cancellation access",result[0]==0 and version()=="50" and before_policy==committed_order_state() and sql("SELECT has_function_privilege('scope_runtime','commerce.cancel_customer_order(uuid,bigint,bigint)','EXECUTE') AND NOT has_function_privilege('scope_runtime','commerce.cancel_and_restock(uuid,bigint,bigint)','EXECUTE')")=="t")
        result=finish(start(migrations,51))
        if result[0]:print("Delivery destination and custody recovery migration diagnostic",result[2][-2000:],flush=True)
        check("v51 preserves retained order inventory and ledger without granting private transition access",result[0]==0 and version()=="51" and before_policy==committed_order_state() and sql("SELECT NOT has_function_privilege('scope_runtime','fulfillment.transition(uuid,bigint,bigint,text,bigint)','EXECUTE') AND NOT has_function_privilege('scope_runtime','commerce.cancel_and_restock(uuid,bigint,bigint)','EXECUTE')")=="t")
        result=finish(start(migrations,52))
        check("v52 preserves retained orders, stock, ledger and pending checkout identities",result[0]==0 and version()=="52" and before_policy==committed_order_state() and sql(attempt_snapshot)==before_rollback)
        with (SOURCE.parent/"tests/order_handover_serviceability.sql").open() as fixture:
            handover=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("real PostgreSQL preserves committed handover and releases a ready unassigned delivery exactly once",handover.returncode==0)
        check("synthetic order handover fixture rolls back cleanly",before_handover_finance==financial_state() and sql("SELECT count(*) FROM geography.cities")=="0")
        result=finish(start(migrations,53))
        if result[0]:print("Captain destination privacy migration diagnostic",result[2][-2000:],flush=True)
        check("v53 preserves retained orders, stock, ledger, attempts and keeps orders table private",result[0]==0 and version()=="53" and before_policy==committed_order_state() and sql(attempt_snapshot)==before_rollback and sql("SELECT has_table_privilege('scope_runtime','fulfillment.captain_board','SELECT') AND NOT has_table_privilege('scope_runtime','commerce.orders','SELECT,INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/captain_task_destination_privacy.sql").open() as fixture:
            privacy=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("real PostgreSQL enforces pre-claim Captain destination privacy across offer, claim, authorize and reoffer",privacy.returncode==0)
        check("synthetic Captain privacy fixture rolls back cleanly",before_handover_finance==financial_state() and sql("SELECT count(*) FROM geography.cities")=="0")
        result=finish(start(migrations,54))
        if result[0]:print("Store-scoped checkout migration diagnostic",result[2][-2000:],flush=True)
        check("v54 preserves retained reviews and commerce data; list privilege does not grant table access",result[0]==0 and version()=="54" and before_policy==committed_order_state() and sql(attempt_snapshot)==before_rollback and sql("SELECT has_function_privilege('scope_runtime','commerce.list_checkout_attempts(uuid)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.checkout_attempts','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,55))
        if result[0]:print("Checkout journey migration diagnostic",result[2][-2000:],flush=True)
        unchanged_reviews=sql("SELECT jsonb_agg(to_jsonb(a)-'journey_id' ORDER BY request_id) FROM commerce.checkout_attempts a")==before_rollback
        check("v55 retains reviewed commands and committed effects without inventing old journey relations",result[0]==0 and version()=="55" and unchanged_reviews and before_policy==committed_order_state() and sql("SELECT count(*) FROM commerce.checkout_journeys")=="0")
        check("new journey functions do not grant runtime direct table writes",sql("SELECT has_function_privilege('scope_runtime','commerce.read_checkout_journey(uuid,uuid)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.checkout_journeys','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,56))
        if result[0]:print("Store discovery migration diagnostic",result[2][-2000:],flush=True)
        check("v56 retains prior publication reach, orders and stock with no independent table access",result[0]==0 and version()=="56" and before_policy==committed_order_state() and sql("SELECT count(*) FROM merchants.direct_stores")==sql("SELECT count(*) FROM merchants.published_stores") and sql("SELECT NOT has_table_privilege('scope_runtime','merchants.store_drafts','UPDATE,INSERT,DELETE')")=="t")
        result=finish(start(migrations,57))
        check("v57 changes only pre-authorization policy without rewriting custody, stock or money",result[0]==0 and version()=="57" and before_policy==committed_order_state() and sql("SELECT NOT has_function_privilege('scope_runtime','fulfillment.transition(uuid,bigint,bigint,text,bigint)','EXECUTE')")=="t")
        result=finish(start(migrations,58))
        check("v58 adds owner-scoped bounded journey history without direct journey table access",result[0]==0 and version()=="58" and sql("SELECT has_function_privilege('scope_runtime','commerce.list_checkout_journeys(uuid,integer)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.checkout_journeys','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,59))
        check("v59 adds cursor-based history paging under the same owner and table boundaries",result[0]==0 and version()=="59" and sql("SELECT has_function_privilege('scope_runtime','commerce.list_checkout_journeys(uuid,integer,uuid)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.checkout_journeys','SELECT,INSERT,UPDATE,DELETE')")=="t")
        before_delivery_sources=committed_order_state()
        result=finish(start(migrations,60))
        check("v60 preserves existing order projections, stock and ledger while retaining existing Store Captain delivery routes",result[0]==0 and version()=="60" and before_delivery_sources[0]==sql("SELECT COALESCE(jsonb_agg(to_jsonb(x)-'delivery_source' ORDER BY id),'[]'::jsonb) FROM commerce.orders x") and before_delivery_sources[1:]==committed_order_state()[1:] and sql("SELECT NOT EXISTS(SELECT FROM commerce.orders WHERE (handover_method='delivery' AND delivery_source IS DISTINCT FROM 'store') OR (handover_method IS DISTINCT FROM 'delivery' AND delivery_source IS NOT NULL))") == "t")
        check("v60 exposes source-scoped reads and a least-privilege atomic checkout writer",sql("SELECT has_function_privilege('scope_runtime','commerce.create_order_with_delivery_source(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.orders','SELECT,INSERT,UPDATE,DELETE')") == "t")
        before_eligibility=committed_order_state()
        result=finish(start(migrations,61))
        check("v61 preserves orders, stock, ledger and restricted transition access",result[0]==0 and version()=="61" and before_eligibility==committed_order_state() and sql("SELECT NOT has_function_privilege('scope_runtime','fulfillment.transition(uuid,bigint,bigint,text,bigint)','EXECUTE')")=="t")
        result=finish(start(migrations,62))
        check("v62 retains order state and scoped board access without direct order access",result[0]==0 and version()=="62" and before_eligibility==committed_order_state() and sql("SELECT has_column_privilege('scope_runtime','fulfillment.captain_board','delivery_source','SELECT') AND NOT has_table_privilege('scope_runtime','commerce.orders','SELECT')")=="t")
        before_projection=sql(attempt_snapshot)
        result=finish(start(migrations,63))
        check("v63 preserves reviewed attempts, orders, stock and ledger",result[0]==0 and version()=="63" and sql(attempt_snapshot)==before_projection and before_eligibility==committed_order_state())
        with (SOURCE.parent/"tests/delivery_sources.sql").open() as fixture:
            sources=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("real PostgreSQL routes platform and Store delivery offers to their selected Captain pools",sources.returncode==0)
        check("delivery source fixture rolls back cleanly",financial_state()==before_handover_finance and sql("SELECT count(*) FROM geography.cities")=="0")
        result=finish(start(migrations,64))
        check("v64 preserves orders, stock, ledger and defaults both delivery sources enabled",result[0]==0 and version()=="64" and before_eligibility==committed_order_state() and sql("SELECT bool_and(store_delivery_enabled AND platform_delivery_enabled) FROM merchants.store_availability") in ("t",""))
        with (SOURCE.parent/"tests/store_delivery_sources.sql").open() as fixture:
            store_sources=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("real PostgreSQL enforces Store delivery source configuration",store_sources.returncode==0)
        check("store delivery sources fixture rolls back cleanly",financial_state()==before_handover_finance and sql("SELECT count(*) FROM geography.cities")=="0")
        result=finish(start(migrations,65))
        check("v65 preserves orders, stock, ledger and keeps customer_addresses private",result[0]==0 and version()=="65" and before_eligibility==committed_order_state() and sql("SELECT has_table_privilege('scope_runtime','geography.customer_saved_addresses','SELECT') AND NOT has_table_privilege('scope_runtime','geography.customer_addresses','SELECT')")=="t")
        with (SOURCE.parent/"tests/customer_addresses.sql").open() as fixture:
            addr_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("real PostgreSQL enforces Customer saved addresses isolation, defaults, limits and inactive areas",addr_fixture.returncode==0)
        check("customer addresses fixture rolls back cleanly",financial_state()==before_handover_finance and sql("SELECT count(*) FROM geography.cities")=="0")
        movement_snapshot="SELECT coalesce(jsonb_agg(to_jsonb(m) ORDER BY id),'[]'::jsonb) FROM inventory.movements m"
        before_movement_page=sql(movement_snapshot)
        result=finish(start(migrations,66))
        check("v66 preserves every earlier movement, order, stock reservation and ledger posting",result[0]==0 and version()=="66" and before_movement_page==sql(movement_snapshot) and before_eligibility==committed_order_state())
        check("v66 exposes only owner-scoped movement history to the runtime role",sql("SELECT has_function_privilege('scope_runtime','inventory.owner_stock_movements(uuid,bigint,bigint,bigint)','EXECUTE') AND NOT has_function_privilege('scope_runtime','inventory.stock_movements_page(uuid,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','inventory.movements','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,67))
        check("v67 does not invent branches or change existing stock and orders",result[0]==0 and version()=="67" and sql("SELECT count(*) FROM merchants.store_branches")=="0" and before_eligibility==committed_order_state() and before_movement_page==sql(movement_snapshot))
        check("v67 scopes branch access to owner functions rather than raw rows",sql("SELECT has_function_privilege('scope_runtime','merchants.list_store_branches(uuid,bigint)','EXECUTE') AND has_function_privilege('scope_runtime','merchants.save_store_branch(uuid,bigint,uuid,bigint,text,text,bigint,boolean)','EXECUTE') AND NOT has_table_privilege('scope_runtime','merchants.store_branches','SELECT,INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','merchants.branch_directory','SELECT')")=="t")

        result=finish(start(migrations,68))
        check("v68 makes no branch address public by inference and assigns no historical order a pickup branch",result[0]==0 and version()=="68" and sql("SELECT NOT EXISTS(SELECT FROM merchants.store_branches WHERE pickup_public) AND NOT EXISTS(SELECT FROM commerce.order_pickup_locations)")=="t")
        check("v68 preserves earlier order, stock movement and financial snapshots",before_eligibility==committed_order_state() and before_movement_page==sql(movement_snapshot) and sql("SELECT NOT has_table_privilege('scope_runtime','commerce.order_pickup_locations','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,69))
        check("v69 settlement read leaves orders, stock and journal history unchanged",result[0]==0 and version()=="69" and before_eligibility==committed_order_state() and before_movement_page==sql(movement_snapshot))
        check("v69 adds exact Operator read without runtime access to raw journal",sql("SELECT has_function_privilege('scope_runtime','finance.read_order_settlement(uuid,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','finance.journal_entries','SELECT,INSERT,UPDATE,DELETE')")=="t")
        reservation_snapshot="SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY order_id,stock_id),'[]'::jsonb) FROM inventory.reservations r"
        before_reservation_page=sql(reservation_snapshot)
        result=finish(start(migrations,70))
        check("v70 preserves all prior reservation and movement records and committed orders",result[0]==0 and version()=="70" and before_reservation_page==sql(reservation_snapshot) and before_movement_page==sql(movement_snapshot) and before_eligibility==committed_order_state())
        check("v70 gives the runtime only the scoped reservation projection",sql("SELECT has_function_privilege('scope_runtime','inventory.owner_stock_reservations(uuid,bigint,bigint,bigint)','EXECUTE') AND NOT has_function_privilege('scope_runtime','inventory.stock_reservations_page(uuid,timestamptz,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','inventory.reservations','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,71))
        if result[0]: print("Branch stock migration diagnostic",result[2][-2000:],flush=True)
        check("v71 preserves committed Orders, financial effects, old Stock, reservations and movements",result[0]==0 and version()=="71" and before_eligibility==committed_order_state() and before_reservation_page==sql(reservation_snapshot) and before_movement_page==sql(movement_snapshot.replace("to_jsonb(m)","to_jsonb(m)-'transfer_id'")))
        check("v71 assigns no historical Stock to a branch and grants no raw stock transfer permissions",sql("SELECT NOT EXISTS(SELECT FROM inventory.stock WHERE branch_id IS NOT NULL) AND has_function_privilege('scope_runtime','inventory.transfer_branch_stock(uuid,bigint,bigint,uuid,uuid,text,integer,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','inventory.branch_transfers','SELECT,INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','inventory.stock','INSERT,UPDATE,DELETE')")=="t")
        items_before=sql("SELECT coalesce(jsonb_agg(to_jsonb(oi) ORDER BY order_id,item_id),'[]'::jsonb) FROM commerce.order_items oi")
        result=finish(start(migrations,72))
        if result[0]: print("Branch checkout migration diagnostic",result[2][-2000:],flush=True)
        check("v72 retains every earlier order item and does not reassign inventory obligations",result[0]==0 and version()=="72" and items_before==sql("SELECT coalesce(jsonb_agg(to_jsonb(oi)-'catalog_stock_id' ORDER BY order_id,item_id),'[]'::jsonb) FROM commerce.order_items oi") and before_reservation_page==sql(reservation_snapshot) and before_eligibility==committed_order_state())
        check("v72 keeps direct branch allocation private and historic line bindings intact",sql("SELECT NOT has_function_privilege('scope_runtime','commerce.create_order_on_stock(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,uuid)','EXECUTE') AND NOT EXISTS(SELECT FROM commerce.order_items WHERE catalog_stock_id<>stock_id)")=="t")
        result=finish(start(migrations,73))
        if result[0]: print("After-delivery migration diagnostic",result[2][-2000:],flush=True)
        check("v73 creates no historical complaints and preserves commerce, stock and finance",result[0]==0 and version()=="73" and before_eligibility==committed_order_state() and before_reservation_page==sql(reservation_snapshot) and sql("SELECT count(*) FROM commerce.after_delivery_reviews")=="0")
        check("v73 limits review and receipt changes to scoped functions",sql("SELECT has_function_privilege('scope_runtime','commerce.request_after_delivery_review(uuid,bigint,text)','EXECUTE') AND has_function_privilege('scope_runtime','commerce.ack_after_delivery_review(uuid,bigint,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.after_delivery_reviews','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,74))
        if result[0]: print("Return inspection migration diagnostic",result[2][-2000:],flush=True)
        check("v74 does not infer physical returns or change old orders, stock, reserves or ledger",result[0]==0 and version()=="74" and before_eligibility==committed_order_state() and before_reservation_page==sql(reservation_snapshot) and sql("SELECT count(*) FROM commerce.return_inspections")=="0")
        check("v74 runtime has only the scoped return command and no raw intake or projection access",sql("SELECT has_function_privilege('scope_runtime','commerce.record_return_inspection(uuid,bigint,bigint,bigint,text,integer,text)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.return_inspections','SELECT,INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','commerce.return_inspection_projection','SELECT')")=="t")
        result=finish(start(migrations,75))
        if result[0]: print("Return payment evidence migration diagnostic",result[2][-2000:],flush=True)
        check("v75 only adds evidence reads and preserves original Commerce, inventory and finance",result[0]==0 and version()=="75" and before_eligibility==committed_order_state() and before_reservation_page==sql(reservation_snapshot) and sql("SELECT count(*) FROM commerce.return_inspections")=="0")
        check("v75 exposes a scoped evidence function without granting raw ledger access",sql("SELECT has_function_privilege('scope_runtime','finance.read_return_payment_evidence(uuid,bigint,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','finance.journal_entries','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,76))
        if result[0]: print("Return evidence attestation migration diagnostic",result[2][-2000:],flush=True)
        check("v76 creates no inferred attestations or financial effects",result[0]==0 and version()=="76" and before_eligibility==committed_order_state() and before_reservation_page==sql(reservation_snapshot) and sql("SELECT count(*) FROM finance.return_evidence_attestations")=="0")
        check("v76 grants only attestation and scoped page, never raw snapshots",sql("SELECT has_function_privilege('scope_runtime','finance.attest_return_evidence(uuid,bigint,bigint,text)','EXECUTE') AND has_function_privilege('scope_runtime','finance.read_return_payment_evidence_page(uuid,bigint,bigint,boolean)','EXECUTE') AND NOT has_table_privilege('scope_runtime','finance.return_evidence_attestations','SELECT,INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','finance.return_evidence_snapshot(bigint,bigint)','EXECUTE')")=="t")
        result=finish(start(migrations,77))
        if result[0]: print("Customer order page migration diagnostic",result[2][-2000:],flush=True)
        check("v77 only adds a bounded Customer read without changing historical orders, stock or money", result[0]==0 and version()=="77" and before_eligibility==committed_order_state() and before_reservation_page==sql(reservation_snapshot))
        check("v77 grants scoped page selection but not raw orders",sql("SELECT has_function_privilege('scope_runtime','commerce.customer_order_page_ids(uuid,text,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.orders','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,78))
        if result[0]: print("Merchant order page migration diagnostic",result[2][-2000:],flush=True)
        check("v78 preserves retained orders, stock and financial state", result[0]==0 and version()=="78" and before_eligibility==committed_order_state() and before_reservation_page==sql(reservation_snapshot))
        check("v78 grants scoped Store page selection but not raw orders",sql("SELECT has_function_privilege('scope_runtime','commerce.store_order_page_ids(uuid,bigint,text,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.orders','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,79))
        if result[0]: print("Store order follow-up migration diagnostic",result[2][-2000:],flush=True)
        check("v79 derives follow-up without mutating orders, stock or money",result[0]==0 and version()=="79" and before_eligibility==committed_order_state() and before_reservation_page==sql(reservation_snapshot))
        check("v79 keeps review and inspection tables private",sql("SELECT NOT has_table_privilege('scope_runtime','commerce.after_delivery_reviews','SELECT') AND NOT has_table_privilege('scope_runtime','commerce.return_inspections','SELECT')")=="t")
        result=finish(start(migrations,80))
        if result[0]: print("Order conversation migration diagnostic",result[2][-2000:],flush=True)
        check("v80 adds an empty conversation journal without changing existing obligations",
              result[0]==0 and version()=="80" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot) and sql("SELECT count(*) FROM commerce.order_messages")=="0")
        check("v80 exposes only scoped message operations",
              sql("SELECT has_function_privilege('scope_runtime','commerce.read_order_messages(uuid,bigint,bigint,bigint)','EXECUTE') AND has_function_privilege('scope_runtime','commerce.send_order_message(uuid,bigint,bigint,uuid,text)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.order_messages','SELECT,INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','commerce.order_message_actor(uuid,bigint,bigint)','EXECUTE')")=="t")
        result=finish(start(migrations,81))
        if result[0]: print("Message read migration diagnostic",result[2][-2000:],flush=True)
        check("v81 preserves obligations and starts without invented read positions",
              result[0]==0 and version()=="81" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot) and sql("SELECT count(*) FROM commerce.order_message_reads")=="0")
        check("v81 exposes only scoped read operations",
              sql("SELECT has_function_privilege('scope_runtime','commerce.mark_order_messages_read(uuid,bigint,bigint,bigint)','EXECUTE') AND has_function_privilege('scope_runtime','commerce.unread_order_messages(uuid,bigint,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.order_message_reads','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,82))
        if result[0]: print("Message history migration diagnostic",result[2][-2000:],flush=True)
        check("v82 adds only a notification history projection",
              result[0]==0 and version()=="82" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot))
        check("v82 exposes only scoped history",
              sql("SELECT has_function_privilege('scope_runtime','commerce.order_message_notification_history(uuid,bigint,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.order_messages','SELECT')")=="t")
        result=finish(start(migrations,83))
        if result[0]: print("Support migration diagnostic",result[2][-2000:],flush=True)
        check("v83 preserves obligations without inventing support cases",
              result[0]==0 and version()=="83" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot) and sql("SELECT count(*) FROM support.cases")=="0")
        check("v83 exposes scoped support commands without direct journal access",
              sql("SELECT has_function_privilege('scope_runtime','support.create_case(uuid,bigint,uuid,text,text)','EXECUTE') AND NOT has_function_privilege('scope_runtime','support.actor(uuid,boolean)','EXECUTE') AND NOT has_table_privilege('scope_runtime','support.cases','SELECT,INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','support.messages','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,84))
        if result[0]: print("Support activity migration diagnostic",result[2][-2000:],flush=True)
        check("v84 preserves obligations and support access",
              result[0]==0 and version()=="84" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot)
              and sql("SELECT has_function_privilege('scope_runtime','support.list_cases(uuid,boolean,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','support.messages','SELECT')")=="t")
        result=finish(start(migrations,85))
        if result[0]: print("Support explanation migration diagnostic",result[2][-2000:],flush=True)
        check("v85 preserves obligations and exposes only explained resolution",
              result[0]==0 and version()=="85" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot)
              and sql("SELECT has_function_privilege('scope_runtime','support.resolve(uuid,bigint,text)','EXECUTE') AND NOT has_function_privilege('scope_runtime','support.resolve(uuid,bigint)','EXECUTE')")=="t")
        result=finish(start(migrations,86))
        if result[0]: print("Support notes migration diagnostic",result[2][-2000:],flush=True)
        check("v86 preserves obligations and protects internal notes",
              result[0]==0 and version()=="86" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot)
              and sql("SELECT has_function_privilege('scope_runtime','support.read_notes(uuid,bigint,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','support.internal_notes','SELECT,INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','support.note_json(support.internal_notes)','EXECUTE')")=="t")
        result=finish(start(migrations,87))
        if result[0]: print("Store favorites migration diagnostic",result[2][-2000:],flush=True)
        check("v87 preserves obligations and protects Customer favorites",
              result[0]==0 and version()=="87" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot)
              and sql("SELECT has_function_privilege('scope_runtime','discovery.favorite_state(uuid,bigint,boolean)','EXECUTE') AND NOT has_table_privilege('scope_runtime','discovery.store_favorites','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,88))
        if result[0]: print("Support notification migration diagnostic",result[2][-2000:],flush=True)
        check("v88 preserves obligations and protects notification journal",
              result[0]==0 and version()=="88" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot)
              and sql("SELECT has_function_privilege('scope_runtime','support.unread_notifications(uuid,bigint)','EXECUTE') AND has_function_privilege('scope_runtime','support.read_notification(uuid,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','support.notifications','SELECT,INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','support.notify_reply()','EXECUTE')")=="t")
        result=finish(start(migrations,89))
        if result[0]: print("Support history migration diagnostic",result[2][-2000:],flush=True)
        check("v89 preserves obligations and scopes notification history",
              result[0]==0 and version()=="89" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot)
              and sql("SELECT has_function_privilege('scope_runtime','support.notification_history(uuid,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','support.notifications','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,90))
        if result[0]: print("Support queue migration diagnostic",result[2][-2000:],flush=True)
        check("v90 preserves obligations and scopes Operator queue",
              result[0]==0 and version()=="90" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot)
              and sql("SELECT has_function_privilege('scope_runtime','support.operator_queue(uuid,bigint,text)','EXECUTE') AND NOT has_table_privilege('scope_runtime','support.cases','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,91))
        if result[0]: print("Support escalation migration diagnostic",result[2][-2000:],flush=True)
        check("v91 preserves obligations and protects escalation records",
              result[0]==0 and version()=="91" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot)
              and sql("SELECT has_function_privilege('scope_runtime','support.escalate(uuid,bigint,uuid,text)','EXECUTE') AND NOT has_table_privilege('scope_runtime','support.escalations','SELECT,INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','support.escalation_json(support.escalations)','EXECUTE')")=="t")
        result=finish(start(migrations,92))
        if result[0]: print("Store rating migration diagnostic",result[2][-2000:],flush=True)
        check("v92 preserves obligations and protects Store ratings",
              result[0]==0 and version()=="92" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot)
              and sql("SELECT has_function_privilege('scope_runtime','discovery.order_store_rating(uuid,bigint,integer)','EXECUTE') AND NOT has_table_privilege('scope_runtime','discovery.store_ratings','SELECT,INSERT,UPDATE,DELETE')")=="t")
        result=finish(start(migrations,93))
        if result[0]: print("Store review migration diagnostic",result[2][-2000:],flush=True)
        check("v93 preserves obligations and protects review moderation",
              result[0]==0 and version()=="93" and before_eligibility==committed_order_state()
              and before_reservation_page==sql(reservation_snapshot)
              and sql("SELECT has_function_privilege('scope_runtime','discovery.decide_review(uuid,bigint,text,text)','EXECUTE') AND NOT has_table_privilege('scope_runtime','discovery.store_reviews','SELECT,INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','discovery.review_json(discovery.store_reviews,text)','EXECUTE')")=="t")
        result=finish(start(migrations,94))
        if result[0]: print("Pickup location migration diagnostic",result[2][-2000:],flush=True)
        check("v94 preserves existing obligations without inventing pickup locations",
              result[0]==0 and version()=="94" and before_eligibility==committed_order_state()
              and sql("SELECT count(*) FROM fulfillment.pickup_locations")=="0"
              and sql("SELECT NOT has_table_privilege('scope_runtime','fulfillment.pickup_locations','SELECT,INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/delivery_sources.sql").open() as fixture:
            pickup_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("real PostgreSQL captures pickup locations and restricts them to assigned Captains",pickup_fixture.returncode==0)
        result=finish(start(migrations,95))
        if result[0]: print("Order voice migration diagnostic",result[2][-2000:],flush=True)
        check("v95 preserves obligations and protects private audio",
              result[0]==0 and version()=="95" and before_eligibility==committed_order_state()
              and sql("SELECT count(*) FROM commerce.order_message_audio")=="0"
              and sql("SELECT has_function_privilege('scope_runtime','commerce.send_order_audio(uuid,bigint,bigint,uuid,text,bytea)','EXECUTE') AND has_function_privilege('scope_runtime','commerce.read_order_audio(uuid,bigint,bigint,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.order_message_audio','SELECT,INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/order_voice_messages.sql").open() as fixture:
            voice_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("private voice messages authorize, replay and reject conflicts",voice_fixture.returncode==0)
        result=finish(start(migrations,96))
        if result[0]: print("Android push migration diagnostic",result[2][-2000:],flush=True)
        check("v96 preserves obligations and protects device tokens",
              result[0]==0 and version()=="96" and before_eligibility==committed_order_state()
              and sql("SELECT count(*) FROM notifications.android_devices")=="0"
              and sql("SELECT has_function_privilege('scope_runtime','notifications.claim_android(uuid)','EXECUTE') AND NOT has_table_privilege('scope_runtime','notifications.android_devices','SELECT,INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/android_push.sql").open() as fixture:
            push_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Android push scopes recipients, leases and removes registrations",push_fixture.returncode==0)
        # Qualify dispatch fencing against the matching historical schema.
        # The candidate functions and fixture are rolled back together.
        candidate=(SOURCE/"00259_push_dispatch_authorization.sql").read_text()
        fixture=(SOURCE.parent/"tests/android_push.sql").read_text()
        fixture=fixture.replace("BEGIN;", "", 1).replace("ROLLBACK;", "")
        push=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                    input="BEGIN;\n"+candidate+"\n"+fixture+"\nROLLBACK;\n",
                    capture_output=True,text=True,timeout=30)
        if push.returncode: print("Android dispatch fixture:",push.stderr[-2500:],flush=True)
        check("Android dispatch revalidates recipients and bounds abandoned leases",push.returncode==0)
        result=finish(start(migrations,97))
        if result[0]: print("Live location migration diagnostic",result[2][-2000:],flush=True)
        check("v97 preserves obligations and protects live locations",
              result[0]==0 and version()=="97" and before_eligibility==committed_order_state()
              and sql("SELECT has_function_privilege('scope_runtime','fulfillment.write_live_location(uuid,bigint,uuid,double precision,double precision)','EXECUTE') AND NOT has_table_privilege('scope_runtime','fulfillment.live_locations','SELECT,INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/captain_live_location.sql").open() as fixture:
            location_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Captain live location enforces consent sessions and recipient scope",location_fixture.returncode==0)
        result=finish(start(migrations,98))
        if result[0]: print("GTIN migration diagnostic",result[2][-2000:],flush=True)
        check("v98 preserves obligations and protects SKU identifiers",
              result[0]==0 and version()=="98" and before_eligibility==committed_order_state()
              and sql("SELECT NOT has_table_privilege('scope_runtime','catalog.sku_gtins','SELECT,INSERT,UPDATE,DELETE')")== "t")
        with (SOURCE.parent/"tests/catalog_gtins.sql").open() as fixture:
            gtin_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Store GTIN validation, ownership and retries",gtin_fixture.returncode==0)
        result=finish(start(migrations,99))
        if result[0]: print("Catalog image migration diagnostic",result[2][-2000:],flush=True)
        check("v99 preserves obligations and protects catalog images",
              result[0]==0 and version()=="99" and before_eligibility==committed_order_state()
              and sql("SELECT NOT has_table_privilege('scope_runtime','catalog.sku_images','SELECT,INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/catalog_images.sql").open() as fixture:
            image_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Catalog images scope publication, ownership and replacement",image_fixture.returncode==0)
        result=finish(start(migrations,100))
        if result[0]: print("Order document migration diagnostic",result[2][-2000:],flush=True)
        check("v100 preserves obligations and protects order documents",
              result[0]==0 and version()=="100" and before_eligibility==committed_order_state()
              and sql("SELECT NOT has_table_privilege('scope_runtime','commerce.order_message_documents','SELECT,INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/order_documents.sql").open() as fixture:
            document_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Order documents enforce participant scope and exact retries",document_fixture.returncode==0)
        result=finish(start(migrations,101))
        if result[0]: print("Store appearance migration diagnostic",result[2][-2000:],flush=True)
        check("v101 protects store appearance history",result[0]==0 and version()=="101"
              and sql("SELECT NOT has_table_privilege('scope_runtime','merchants.store_appearance','SELECT,INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/store_appearance.sql").open() as fixture:
            appearance_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Store appearance validates, scopes, publishes and restores revisions",appearance_fixture.returncode==0)
        result=finish(start(migrations,102))
        if result[0]: print("Application appearance migration diagnostic",result[2][-2000:],flush=True)
        check("v102 installs application appearance without exposing tables",result[0]==0 and version()=="102"
              and sql("SELECT NOT has_table_privilege('scope_runtime','appearance.personal','SELECT,INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/application_appearance_v102.sql").open() as fixture:
            appearance_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("v102 application appearance validates its historical contract",appearance_fixture.returncode==0)
        result=finish(start(migrations,103))
        if result[0]: print("Store activity migration diagnostic",result[2][-2000:],flush=True)
        check("v103 installs Store activity without exposing orders",result[0]==0 and version()=="103"
              and sql("SELECT NOT has_table_privilege('scope_runtime','commerce.orders','SELECT')")=="t")
        with (SOURCE.parent/"tests/store_order_activity.sql").open() as fixture:
            activity_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Store activity scopes counts to authorized Stores and the requested period",activity_fixture.returncode==0)
        candidate=(SOURCE/"00260_pending_store_orders.sql").read_text()
        fixture=(SOURCE.parent/"tests/store_order_activity.sql").read_text()
        fixture=fixture.replace("BEGIN;", "", 1).replace("ROLLBACK;", "")
        pending=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                       input="BEGIN;\n"+candidate+"\nSET LOCAL bthwani.test_pending_orders='on';\n"+fixture+"\nROLLBACK;\n",
                       capture_output=True,text=True,timeout=30)
        if pending.returncode: print("Pending order fixture:",pending.stderr[-2500:],flush=True)
        check("Pending Store orders filter before pagination and respect ownership",pending.returncode==0)
        result=finish(start(migrations,104))
        if result[0]: print("Location stop migration diagnostic",result[2][-2000:],flush=True)
        check("v104 grants only scoped location stop execution",result[0]==0 and version()=="104"
              and sql("SELECT has_function_privilege('scope_runtime','fulfillment.clear_live_location_session(uuid,bigint,uuid)','EXECUTE') AND NOT has_table_privilege('scope_runtime','fulfillment.location_sessions','DELETE')")=="t")
        result=finish(start(migrations,105))
        if result[0]: print("Captain history migration diagnostic",result[2][-2000:],flush=True)
        check("v105 exposes only the Captain history projection",result[0]==0 and version()=="105"
              and sql("SELECT has_table_privilege('scope_runtime','fulfillment.captain_completed_missions','SELECT') AND NOT has_table_privilege('scope_runtime','fulfillment.deliveries','SELECT')")=="t")
        result=finish(start(migrations,106))
        if result[0]: print("Store performance migration diagnostic",result[2][-2000:],flush=True)
        check("v106 installs Store performance without exposing orders or order items",
              result[0]==0 and version()=="106"
              and sql("SELECT has_function_privilege('scope_runtime','commerce.store_performance(uuid,bigint,integer)','EXECUTE') AND has_function_privilege('scope_runtime','commerce.store_order_activity(uuid,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.orders','SELECT') AND NOT has_table_privilege('scope_runtime','commerce.order_items','SELECT')")=="t")
        with (SOURCE.parent/"tests/store_order_activity.sql").open() as fixture:
            activity_compat_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Store activity compatibility preserves its authorized seven-day contract",activity_compat_fixture.returncode==0)
        result=finish(start(migrations,107))
        if result[0]: print("Operator platform analytics migration diagnostic",result[2][-2000:],flush=True)
        check("v107 installs Operator platform analytics without exposing raw tables",
              result[0]==0 and version()=="107"
              and sql("SELECT has_function_privilege('scope_runtime','commerce.operator_platform_analytics(integer)','EXECUTE') AND NOT has_table_privilege('scope_runtime','commerce.orders','SELECT')")=="t")
        with (SOURCE.parent/"tests/operator_platform_analytics.sql").open() as fixture:
            op_analytics_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Operator platform analytics computes windows, currencies, top stores and platform snapshot",op_analytics_fixture.returncode==0)
        result=finish(start(migrations,108))
        if result[0]: print("Promotions coupons migration diagnostic",result[2][-2000:],flush=True)
        check("v108 installs promotions coupons without exposing raw table",
              result[0]==0 and version()=="108"
              and sql("SELECT has_function_privilege('scope_runtime','promotions.list_store_coupons(uuid,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','promotions.coupons','SELECT')")=="t")
        with (SOURCE.parent/"tests/promotions_coupons.sql").open() as fixture:
            promotions_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Promotions coupons enforce ownership, math, caps, revision conflicts and public preview",promotions_fixture.returncode==0)
        result=finish(start(migrations,109))
        if result[0]: print("Store staff grants migration diagnostic",result[2][-2000:],flush=True)
        check("v109 installs store staff grants without exposing raw table",
              result[0]==0 and version()=="109"
              and sql("SELECT has_function_privilege('scope_runtime','identity.list_store_staff(uuid,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','identity.store_staff_grants','SELECT')")=="t")
        with (SOURCE.parent/"tests/store_staff_grants.sql").open() as fixture:
            staff_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Store staff grants enforce ownership separation, no escalation, revision conflicts and revocation",staff_fixture.returncode==0)
        result=finish(start(migrations,110))
        if result[0]: print("Captain vehicles migration diagnostic",result[2][-2000:],flush=True)
        check("v110 installs captain vehicles without exposing raw table",
              result[0]==0 and version()=="110"
              and sql("SELECT has_function_privilege('scope_runtime','fulfillment.get_captain_vehicle(uuid)','EXECUTE') AND NOT has_table_privilege('scope_runtime','fulfillment.captain_vehicles','SELECT')")=="t")
        with (SOURCE.parent/"tests/captain_vehicles.sql").open() as fixture:
            vehicles_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Captain vehicles enforce verification reset on edit, rejection reason and revision conflicts",vehicles_fixture.returncode==0)
        result=finish(start(migrations,111))
        if result[0]: print("Logistics parcels migration diagnostic",result[2][-2000:],flush=True)
        check("v111 installs logistics parcels without exposing raw table",
              result[0]==0 and version()=="111"
              and sql("SELECT has_function_privilege('scope_runtime','logistics.list_customer_parcels(uuid)','EXECUTE') AND NOT has_table_privilege('scope_runtime','logistics.parcel_requests','SELECT')")=="t")
        with (SOURCE.parent/"tests/logistics_parcels.sql").open() as fixture:
            parcels_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Logistics parcels enforce customer isolation, quotes, transitions and revision conflicts",parcels_fixture.returncode==0)
        result=finish(start(migrations,112))
        if result[0]: print("Mobility rides migration diagnostic",result[2][-2000:],flush=True)
        check("v112 installs mobility rides without exposing raw table",
              result[0]==0 and version()=="112"
              and sql("SELECT has_function_privilege('scope_runtime','mobility.list_customer_rides(uuid)','EXECUTE') AND NOT has_table_privilege('scope_runtime','mobility.rides','SELECT')")=="t")
        with (SOURCE.parent/"tests/mobility_rides.sql").open() as fixture:
            rides_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Mobility rides enforce lifecycle, single assignment, customer isolation and cancellation rules",rides_fixture.returncode==0)
        old_subject="(SELECT provider_subject FROM identity.identity_links ORDER BY person_id,provider_subject LIMIT 1)"
        create_legacy=f"logistics.create_parcel_request({old_subject},1,'legacy pickup',2,'legacy dropoff','fixture','legacy parcel')"
        legacy_parcel=sql("SELECT "+create_legacy)
        legacy_id=int(json.loads(legacy_parcel)["id"])
        result=finish(start(migrations,113))
        if result[0]: print("Parcel request identity migration diagnostic",result[2][-2000:],flush=True)
        check("v113 adds owner-scoped parcel identity without rewriting a historical receipt",
              result[0]==0 and version()=="113" and
              sql(f"SELECT logistics.parcel_json(p) FROM logistics.parcel_requests p WHERE id={legacy_id} AND request_id IS NULL")==legacy_parcel)
        check("legacy create remains callable while direct parcel writes stay denied",
              sql("SELECT has_function_privilege('scope_runtime','logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text)','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text,uuid)','EXECUTE') "
                  "AND NOT has_table_privilege('scope_runtime','logistics.parcel_requests','INSERT')")=="t" and
              json.loads(sql("SELECT "+create_legacy))["id"]!=legacy_id)
        readback_key="'13200000-0000-4000-8000-000000000113'::uuid"
        keyed_parcel=sql("SELECT "+create_legacy[:-1]+","+readback_key+")")
        result=finish(start(migrations,114))
        if result[0]: print("Parcel readback migration diagnostic",result[2][-2000:],flush=True)
        check("v114 recovers a v113 receipt and preserves direct parcel access restrictions",
              result[0]==0 and version()=="114" and
              sql(f"SELECT logistics.get_parcel_submission({old_subject},{readback_key})")==keyed_parcel and
              sql("SELECT has_function_privilege('scope_runtime','logistics.get_parcel_submission(uuid,uuid)','EXECUTE') "
                  "AND NOT has_table_privilege('scope_runtime','logistics.parcel_requests','SELECT')")=="t")
        result=finish(start(migrations,115))
        if result[0]: print("Captain parcels migration diagnostic",result[2][-2000:],flush=True)
        check("v115 adds captain parcel assignment without altering existing receipts or table grants",
              result[0]==0 and version()=="115" and
              sql(f"SELECT captain_person_id IS NULL FROM logistics.parcel_requests WHERE id={legacy_id}")=="t" and
              sql("SELECT has_function_privilege('scope_runtime','logistics.captain_list_parcels(uuid)','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','logistics.captain_transition_parcel(uuid,bigint,bigint,text)','EXECUTE') "
                  "AND NOT has_table_privilege('scope_runtime','logistics.parcel_requests','SELECT') "
                  "AND NOT has_table_privilege('scope_runtime','logistics.parcel_requests','UPDATE') "
                  "AND NOT has_table_privilege('scope_runtime','logistics.parcel_requests','INSERT')")=="t")
        non_captain_subject="'14100000-0000-4000-8000-000000000115'::uuid"
        check("v115 captain parcel list returns NULL for non-captain subject",
              sql(f"SELECT logistics.captain_list_parcels({non_captain_subject}) IS NULL")=="t")
        result=finish(start(migrations,116))
        if result[0]: print("Content banners migration diagnostic",result[2][-2000:],flush=True)
        check("v116 installs content banners without exposing raw table",
              result[0]==0 and version()=="116" and
              sql("SELECT has_function_privilege('scope_runtime','content.list_published_banners()','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','content.operator_list_banners()','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','content.operator_create_banner(text,text,text,text,text,text,integer)','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','content.operator_update_banner(bigint,bigint,text,text,text,text,text,text,integer)','EXECUTE') "
                  "AND NOT has_table_privilege('scope_runtime','content.banners','SELECT') "
                  "AND NOT has_table_privilege('scope_runtime','content.banners','INSERT') "
                  "AND NOT has_table_privilege('scope_runtime','content.banners','UPDATE')")=="t")
        banner_draft=sql("SELECT content.operator_create_banner('مسودة اختبارية','','','none','accent','draft',50)")
        banner_pub=sql("SELECT content.operator_create_banner('لافتة منشورة','وصف قصير','تصفح','browse','highlight','published',10)")
        pub_list=json.loads(sql("SELECT content.list_published_banners()"))
        check("v116 published banner list returns only published rows ordered by sort_order",
              len(pub_list)==1 and pub_list[0]["id"]==json.loads(banner_pub)["id"] and json.loads(banner_draft)["status"]=="draft")
        result=finish(start(migrations,117))
        if result[0]: print("Order coupon redemption migration diagnostic",result[2][-2000:],flush=True)
        check("v117 installs order coupon redemption without exposing raw table",
              result[0]==0 and version()=="117" and
              sql("SELECT has_function_privilege('scope_runtime','commerce.create_order_with_coupon(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text)','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','promotions.order_redemption_for_customer(uuid,bigint)','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','promotions.order_redemption_for_store(uuid,bigint,bigint)','EXECUTE') "
                  "AND NOT has_function_privilege('scope_runtime','promotions.redeem_order_coupon(bigint,text,bigint)','EXECUTE') "
                  "AND NOT has_table_privilege('scope_runtime','promotions.order_redemptions','SELECT') "
                  "AND NOT has_table_privilege('scope_runtime','promotions.order_redemptions','INSERT') "
                  "AND NOT has_table_privilege('scope_runtime','promotions.order_redemptions','UPDATE')")=="t")
        result=finish(start(migrations,118))
        if result[0]: print("Coupon release migration diagnostic",result[2][-2000:],flush=True)
        check("v118 installs private coupon release trigger on order close",
              result[0]==0 and version()=="118" and
              sql("SELECT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname='release_coupon_after_order_close' AND tgrelid='commerce.orders'::regclass) "
                  "AND NOT has_function_privilege('scope_runtime','promotions.release_order_coupon(bigint)','EXECUTE') "
                  "AND NOT has_function_privilege('scope_runtime','commerce.release_coupon_on_order_close()','EXECUTE')")=="t")
        result=finish(start(migrations,119))
        if result[0]: print("Captain COD custody migration diagnostic",result[2][-2000:],flush=True)
        check("v119 installs captain COD custody functions without exposing raw table",
              result[0]==0 and version()=="119" and
              sql("SELECT has_function_privilege('scope_runtime','finance.record_cod_collection(uuid,bigint,uuid)','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','finance.list_captain_cod_custody(uuid)','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','finance.list_operator_cod_custody(uuid)','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','finance.settle_cod_handover(uuid,bigint,uuid)','EXECUTE') "
                  "AND NOT has_function_privilege('scope_runtime','finance.cod_custody_json(finance.cod_custody)','EXECUTE') "
                  "AND NOT has_table_privilege('scope_runtime','finance.cod_custody','SELECT') "
                  "AND NOT has_table_privilege('scope_runtime','finance.cod_custody','INSERT') "
                  "AND NOT has_table_privilege('scope_runtime','finance.cod_custody','UPDATE')")=="t")
        with (SOURCE.parent/"tests/captain_cod_custody.sql").open() as fixture:
            cod_test=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=60)
        check("Captain COD custody enforces explicit collect, idempotency, wallet-hold exclusion, role isolation and zero-sum handover",
              cod_test.returncode==0)
        result=finish(start(migrations,120))
        if result[0]: print("Captain vehicle documents migration diagnostic",result[2][-2000:],flush=True)
        check("v120 installs captain vehicle document functions without exposing raw table",
              result[0]==0 and version()=="120" and
              sql("SELECT has_function_privilege('scope_runtime','fulfillment.list_captain_vehicle_documents(uuid)','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','fulfillment.upsert_captain_vehicle_document(uuid,text,text,date,bigint)','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','fulfillment.operator_list_vehicle_documents()','EXECUTE') "
                  "AND has_function_privilege('scope_runtime','fulfillment.operator_review_vehicle_document(bigint,text,bigint,text,text)','EXECUTE') "
                  "AND NOT has_function_privilege('scope_runtime','fulfillment.vehicle_document_json(fulfillment.captain_vehicle_documents)','EXECUTE') "
                  "AND NOT has_table_privilege('scope_runtime','fulfillment.captain_vehicle_documents','SELECT') "
                  "AND NOT has_table_privilege('scope_runtime','fulfillment.captain_vehicle_documents','INSERT') "
                  "AND NOT has_table_privilege('scope_runtime','fulfillment.captain_vehicle_documents','UPDATE')")=="t")
        with (SOURCE.parent/"tests/captain_vehicle_documents.sql").open() as fixture:
            doc_test=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=60)
        check("Captain vehicle documents enforce vehicle requirement, optimistic lock, reject note and reset on edit",
              doc_test.returncode==0)
        result=finish(start(migrations,121))
        if result[0]: print("Appearance font migration diagnostic",result[2][-2000:],flush=True)
        check("v121 installs appearance font validation",result[0]==0 and version()=="121")
        with (SOURCE.parent/"tests/application_appearance.sql").open() as fixture:
            appearance_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Current application and store appearance policies, revisions and precedence",appearance_fixture.returncode==0)
        result=finish(start(migrations,122))
        if result[0]: print("Exact coupon percentage migration diagnostic",result[2][-2000:],flush=True)
        check("v122 installs exact coupon percentage arithmetic",result[0]==0 and version()=="122")
        with (SOURCE.parent/"tests/exact_coupon_percentage.sql").open() as fixture:
            coupon_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Percentage preview and redemption preserve exact amounts at the supported limit",coupon_fixture.returncode==0)
        result=finish(start(migrations,123))
        if result[0]: print("Cash readback migration diagnostic",result[2][-2000:],flush=True)
        check("v123 installs explicit cash payment readback",result[0]==0 and version()=="123")
        with (SOURCE.parent/"tests/customer_cash_payment_readback.sql").open() as fixture:
            cash_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Cash collection and handover are distinct from beneficiary settlement",cash_fixture.returncode==0)
        result=finish(start(migrations,124))
        if result[0]: print("Agreement preview migration diagnostic",result[2][-2000:],flush=True)
        check("v124 installs read-only synthetic agreement previews",result[0]==0 and version()=="124")
        with (SOURCE.parent/"tests/synthetic_agreement_preview.sql").open() as fixture:
            preview_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Synthetic agreement previews preserve exact amounts, authorization and ledger",preview_fixture.returncode==0)
        # Seed old reviews before applying the binding migration in this disposable database.
        seed=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],input="""
            INSERT INTO identity.people(id) VALUES (92501);
            INSERT INTO identity.identity_links(provider_subject,person_id)
            VALUES ('92501000-0000-4000-8000-000000000001',92501);
            INSERT INTO fulfillment.captains(person_id,active) VALUES (92501,true);
            SELECT fulfillment.upsert_captain_vehicle('92501000-0000-4000-8000-000000000001','car','A-1','Toyota','Red',0);
            SELECT fulfillment.upsert_captain_vehicle_document('92501000-0000-4000-8000-000000000001','insurance','INS-1',NULL,0);
            SELECT fulfillment.operator_review_vehicle_document(92501,'insurance',1,'verified','old');
            SELECT fulfillment.upsert_captain_vehicle_document('92501000-0000-4000-8000-000000000001','driver_license','LIC-1',NULL,0);
            SELECT fulfillment.operator_review_vehicle_document(92501,'driver_license',1,'verified','license');
        """,text=True,capture_output=True,timeout=30)
        check("Seed historical vehicle reviews before binding migration",seed.returncode==0)
        result=finish(start(migrations,125))
        if result[0]: print("Vehicle review integrity migration diagnostic",result[2][-2000:],flush=True)
        check("v125 installs vehicle review integrity",result[0]==0 and version()=="125")
        with (SOURCE.parent/"tests/vehicle_document_review_integrity.sql").open() as fixture:
            integrity_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Vehicle review binding preserves history and rejects stale revisions",integrity_fixture.returncode==0)
        # Hold the vehicle lock while a stale Operator review attempts to proceed.
        vehicle_writer=sp.Popen(["docker","exec",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores","-c",
            "BEGIN; SELECT fulfillment.upsert_captain_vehicle('92501000-0000-4000-8000-000000000001','car','C-3','Toyota','Red',1); SELECT pg_sleep(4); COMMIT;"],
            stdout=sp.PIPE,stderr=sp.PIPE,text=True)
        children.append(vehicle_writer)
        wait(lambda: sleeping()=="1")
        stale_review=sp.run(["docker","exec",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores","-c",
            "DO $$ BEGIN BEGIN PERFORM fulfillment.operator_review_vehicle_document(92501,'insurance',3,'verified',''); "
            "RAISE EXCEPTION 'stale review accepted'; EXCEPTION WHEN serialization_failure THEN NULL; END; END $$;"],
            capture_output=True,text=True,timeout=20)
        writer_out,writer_err=vehicle_writer.communicate(timeout=20)
        check("Concurrent vehicle change rejects stale document review",
              vehicle_writer.returncode==0 and stale_review.returncode==0 and
              sql("SELECT verification_state='pending' AND revision=4 FROM fulfillment.captain_vehicle_documents WHERE captain_person_id=92501 AND doc_type='insurance'")=="t")
        result=finish(start(migrations,126))
        if result[0]: print("Vehicle context migration diagnostic",result[2][-2000:],flush=True)
        check("v126 installs private vehicle document contexts",result[0]==0 and version()=="126" and
              sql("SELECT has_function_privilege('scope_runtime','fulfillment.operator_vehicle_document_contexts()','EXECUTE') "
                  "AND NOT has_table_privilege('scope_runtime','fulfillment.captain_vehicle_documents','SELECT')")=="t")
        check("Vehicle document contexts contain matching current vehicle identity and document revision",
              sql("""SELECT count(*) FROM jsonb_array_elements(fulfillment.operator_vehicle_document_contexts()) c
                  WHERE c->'document'->>'captainPersonId'='92501'
                    AND c->'document'->>'docType'='insurance' AND c->'document'->>'revision'='4'
                    AND c->'vehicle'->>'plateNumber'='C-3' AND c->'vehicle'->>'makeModel'='Toyota'
                    AND c->'vehicle'->>'revision'='2'""")=="1")
        result=finish(start(migrations,127))
        if result[0]: print("Vehicle inspection migration diagnostic",result[2][-2000:],flush=True)
        check("v127 installs private vehicle inspection reports",result[0]==0 and version()=="127")
        with (SOURCE.parent/"tests/vehicle_inspection_reports.sql").open() as fixture:
            inspection_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Vehicle inspection reports preserve identity, isolation, replay and conflicts",inspection_fixture.returncode==0)
        inspection_writer=sp.Popen(["docker","exec",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores","-c",
            "BEGIN; SELECT fulfillment.submit_vehicle_inspection('92501000-0000-4000-8000-000000000001','92705000-0000-4000-8000-000000000005',2,'none',''); SELECT pg_sleep(4); COMMIT;"],
            stdout=sp.PIPE,stderr=sp.PIPE,text=True)
        children.append(inspection_writer)
        wait(lambda: sleeping()=="1")
        inspection_retry=sp.run(["docker","exec",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores","-c",
            "SELECT fulfillment.submit_vehicle_inspection('92501000-0000-4000-8000-000000000001','92705000-0000-4000-8000-000000000005',2,'none','');"],
            capture_output=True,text=True,timeout=20)
        inspection_writer.communicate(timeout=20)
        check("Concurrent inspection retries retain one report",inspection_writer.returncode==0 and inspection_retry.returncode==0 and
              sql("SELECT count(*) FROM fulfillment.vehicle_inspection_reports WHERE captain_person_id=92501 AND request_id='92705000-0000-4000-8000-000000000005'")=="1")
        result=finish(start(migrations,128))
        if result[0]: print("Recorded cash settlement migration diagnostic",result[2][-2000:],flush=True)
        check("v128 installs recorded cash settlement",result[0]==0 and version()=="128")
        with (SOURCE.parent/"tests/recorded_cash_settlement.sql").open() as fixture:
            recorded_cash=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Recorded cash settlement preserves authorization, amounts and replay",recorded_cash.returncode==0)
        result=finish(start(migrations,129))
        if result[0]: print("Vehicle inspection history migration diagnostic",result[2][-2000:],flush=True)
        check("v129 installs scoped vehicle inspection history",result[0]==0 and version()=="129")
        with (SOURCE.parent/"tests/vehicle_inspection_history.sql").open() as fixture:
            history=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Vehicle inspection history preserves scope, ordering and complete pages",history.returncode==0)
        result=finish(start(migrations,130))
        if result[0]: print("Platform cash coverage migration diagnostic",result[2][-2000:],flush=True)
        check("v130 installs platform Captain cash coverage",result[0]==0 and version()=="130")
        with (SOURCE.parent/"tests/platform_captain_cash_coverage.sql").open() as fixture:
            cash=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Platform cash coverage preserves selection, assignment, settlement and replay",cash.returncode==0)
        with (SOURCE.parent/"tests/platform_captain_cash_coverage.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-v","cash_concurrency=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Platform cash concurrency fixture committed in disposable database",setup.returncode==0)
        def cash_writer(query):
            proc=sp.Popen(["docker","exec",name,"psql","-XAtq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores","-c",query],
                          stdout=sp.PIPE,stderr=sp.PIPE,text=True)
            children.append(proc)
            return proc
        first="(SELECT id FROM commerce.orders WHERE request_id='93003000-0000-4000-8000-000000000011')"
        second="(SELECT id FROM commerce.orders WHERE request_id='93003000-0000-4000-8000-000000000012')"
        captain="'93004000-0000-4000-8000-000000000001'"
        customer="'93003000-0000-4000-8000-000000000001'"
        merchant="'93002000-0000-4000-8000-000000000001'"
        def cash_transition(subject,order,action,extra="NULL"):
            return f"SELECT fulfillment.transition({subject},{order},(SELECT revision FROM commerce.orders WHERE id={order}),'{action}',{extra})"
        sql(f"UPDATE fulfillment.deliveries SET offer_expires_at=clock_timestamp()+interval '2 seconds' WHERE order_id={first}")
        account_lock=cash_writer("BEGIN; SELECT id FROM finance.accounts WHERE owner_type='captain' AND owner_id=93004 AND account_kind='available' AND currency='YER' FOR UPDATE; SELECT pg_sleep(4); COMMIT;")
        wait(lambda:sleeping()=="1")
        expired_claim=cash_writer(cash_transition(captain,first,"claim"))
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%fulfillment.transition%'")=="1")
        lock_result,expired=finish(account_lock),finish(expired_claim)
        check("Offer expiry during coverage contention releases the reservation",lock_result[0]==expired[0]==0 and expired[1].strip()=="-1" and
              sql(f"SELECT count(*) FROM finance.cod_reservations WHERE order_id={first} AND state='reserved'")=="0")
        sql(cash_transition(customer,first,"request"))
        claim1=cash_writer("BEGIN; "+cash_transition(captain,first,"claim")+"; SELECT pg_sleep(4); COMMIT;")
        wait(lambda:sleeping()=="1")
        claim2=cash_writer(cash_transition(captain,second,"claim"))
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%fulfillment.transition%'")=="1")
        check("Concurrent platform cash claim waits for the coverage account",claim1.poll() is None and claim2.poll() is None)
        c1,c2=finish(claim1),finish(claim2)
        check("Concurrent platform claims cannot oversubscribe coverage",c1[0]==c2[0]==0 and c2[1].strip()=="-1" and
              sql("SELECT sum(amount_minor) FROM finance.cod_reservations WHERE captain_person_id=93004 AND state='reserved'")=="500")
        sql(cash_transition(merchant,first,"authorize",f"(SELECT store_id FROM commerce.orders WHERE id={first})"))
        sql(cash_transition(captain,first,"pickup"))
        sql(cash_transition(customer,first,"receive"))
        collect=f"SELECT finance.record_cod_collection({captain},{first},'93004000-0000-4000-8000-000000000099')"
        collect1=cash_writer("BEGIN; "+collect+"; SELECT pg_sleep(4); COMMIT;")
        wait(lambda:sleeping()=="1")
        collect2=cash_writer(collect)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%finance.record_cod_collection%'")=="1")
        t1,t2=finish(collect1),finish(collect2)
        check("Concurrent platform cash collection returns the original receipt once",t1[0]==t2[0]==0 and
              t1[1].strip()==t2[1].strip() and
              sql(f"SELECT count(*) FROM finance.cod_custody WHERE order_id={first}")=="1" and
              sql("SELECT balance_minor FROM finance.accounts WHERE owner_type='captain' AND owner_id=93004 AND account_kind='available' AND currency='YER'")=="250")
        result=finish(start(migrations,131))
        if result[0]: print("Customer cash checkout migration diagnostic",result[2][-2000:],flush=True)
        check("v131 installs customer cash checkout",result[0]==0 and version()=="131")
        with (SOURCE.parent/"tests/customer_cash_checkout.sql").open() as fixture:
            checkout=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Customer cash checkout preserves eligibility, privacy and free pickup",checkout.returncode==0)
        result=finish(start(migrations,132))
        if result[0]: print("Ledger reconciliation migration diagnostic",result[2][-2000:],flush=True)
        check("v132 installs operator account reconciliation",result[0]==0 and version()=="132")
        with (SOURCE.parent/"tests/ledger_account_reconciliation.sql").open() as fixture:
            reconciliation=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Account reconciliation preserves exact amounts, currency and access",reconciliation.returncode==0)
        result=finish(start(migrations,133))
        if result[0]: print("Checkout agreement gaps migration diagnostic",result[2][-2000:],flush=True)
        check("v133 installs scheduled checkout availability",result[0]==0 and version()=="133")
        with (SOURCE.parent/"tests/checkout_agreement_gaps.sql").open() as fixture:
            gaps=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Scheduled gaps reject paid and free checkout without effects",gaps.returncode==0)
        result=finish(start(migrations,134))
        if result[0]: print("Parcel custody migration diagnostic",result[2][-2000:],flush=True)
        check("v134 installs parcel custody authority",result[0]==0 and version()=="134")
        with (SOURCE.parent/"tests/parcel_custody_authority.sql").open() as fixture:
            custody=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Parcel custody cannot be bypassed or repriced",custody.returncode==0)
        result=finish(start(migrations,135))
        if result[0]: print("Captain offer privacy migration diagnostic",result[2][-2000:],flush=True)
        check("v135 installs restricted Captain offers",result[0]==0 and version()=="135")
        with (SOURCE.parent/"tests/captain_offer_privacy.sql").open() as fixture:
            privacy=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Captain offers protect private details until assignment",privacy.returncode==0)
        result=finish(start(migrations,136))
        if result[0]: print("Active service areas migration diagnostic",result[2][-2000:],flush=True)
        check("v136 validates active service areas",result[0]==0 and version()=="136")
        with (SOURCE.parent/"tests/active_service_areas.sql").open() as fixture:
            areas=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("New requests require active areas and historical replay remains valid",areas.returncode==0)
        result=finish(start(migrations,137))
        if result[0]: print("Ride request recovery migration diagnostic",result[2][-2000:],flush=True)
        check("v137 installs ride request recovery",result[0]==0 and version()=="137")
        with (SOURCE.parent/"tests/ride_request_recovery.sql").open() as fixture:
            recovery=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Ride requests preserve identity, privacy and historical replay",recovery.returncode==0)
        result=finish(start(migrations,138))
        if result[0]: print("Captain transport availability migration diagnostic",result[2][-2000:],flush=True)
        check("v138 installs Captain transport availability",result[0]==0 and version()=="138")
        with (SOURCE.parent/"tests/captain_transport_availability.sql").open() as fixture:
            availability=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("New offers require availability while assigned custody continues",availability.returncode==0)
        result=finish(start(migrations,139))
        if result[0]: print("Public GTIN migration diagnostic",result[2][-2000:],flush=True)
        check("v139 installs scoped public barcode discovery",result[0]==0 and version()=="139")
        with (SOURCE.parent/"tests/public_gtin_discovery.sql").open() as fixture:
            gtin=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Public barcode discovery respects publication and stock",gtin.returncode==0)
        result=finish(start(migrations,140))
        check("v140 installs bounded public catalogue pages",result[0]==0 and version()=="140")
        with (SOURCE.parent/"tests/public_catalogue_pages.sql").open() as fixture:
            pages=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Public catalogue pages preserve eligibility and projection order",pages.returncode==0)
        result=finish(start(migrations,141))
        check("v141 installs scoped catalogue image reads",result[0]==0 and version()=="141")
        with (SOURCE.parent/"tests/scoped_catalogue_images.sql").open() as fixture:
            images=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Scoped catalogue images preserve publication and stock eligibility",images.returncode==0)
        result=finish(start(migrations,142))
        check("v142 installs central stock counts",result[0]==0 and version()=="142")
        with (SOURCE.parent/"tests/central_stock_counts.sql").open() as fixture:
            counts=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Central counts preserve held stock and reject stale or conflicting requests",counts.returncode==0)
        result=finish(start(migrations,143))
        check("v143 installs branch stock counts",result[0]==0 and version()=="143")
        with (SOURCE.parent/"tests/branch_stock_counts.sql").open() as fixture:
            branch_counts=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Branch counts preserve location and held stock and reject stale requests",branch_counts.returncode==0)
        result=finish(start(migrations,144))
        check("v144 installs stock receiving",result[0]==0 and version()=="144")
        with (SOURCE.parent/"tests/stock_receiving.sql").open() as fixture:
            receiving=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Receiving preserves reservations and prevents duplicate delivery lines",receiving.returncode==0)
        result=finish(start(migrations,145))
        check("v145 installs branch stock receiving",result[0]==0 and version()=="145")
        with (SOURCE.parent/"tests/branch_stock_receiving.sql").open() as fixture:
            branch_receiving=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Branch receiving creates only the selected location stock",branch_receiving.returncode==0)
        result=finish(start(migrations,146))
        check("v146 installs ledger entry reconciliation",result[0]==0 and version()=="146")
        with (SOURCE.parent/"tests/ledger_entry_reconciliation.sql").open() as fixture:
            reconciliation=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Entry reconciliation detects missing, unbalanced and mixed-currency postings",reconciliation.returncode==0)
        result=finish(start(migrations,147))
        check("v147 installs shared catalogue identities",result[0]==0 and version()=="147")
        with (SOURCE.parent/"tests/shared_catalogue.sql").open() as fixture:
            shared_catalogue=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Shared catalogue preserves Store ownership, revisions and replay",shared_catalogue.returncode==0)
        result=finish(start(migrations,148))
        check("v148 installs shared catalogue review",result[0]==0 and version()=="148")
        with (SOURCE.parent/"tests/shared_catalogue_review.sql").open() as fixture:
            review=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Shared catalogue review respects identity and Store privacy",review.returncode==0)
        result=finish(start(migrations,149))
        check("v149 installs Operator catalogue ownership",result[0]==0 and version()=="149")
        with (SOURCE.parent/"tests/operator_catalogue_ownership.sql").open() as fixture:
            ownership=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Operator catalogue ownership preserves Store offers and restricts identity writes",ownership.returncode==0)
        result=finish(start(migrations,150))
        check("v150 installs scoped catalogue proposals",result[0]==0 and version()=="150")
        with (SOURCE.parent/"tests/catalogue_proposals.sql").open() as fixture:
            proposals=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Catalogue proposals enforce Store privacy, consent and reviewed publication",proposals.returncode==0)
        result=finish(start(migrations,151))
        check("v151 installs catalogue promotion image review",result[0]==0 and version()=="151")
        with (SOURCE.parent/"tests/catalogue_promotion_images.sql").open() as fixture:
            images=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Promotion image fingerprints match the reviewed snapshot",images.returncode==0)
        result=finish(start(migrations,152))
        check("v152 installs catalogue proposal barcode linking",result[0]==0 and version()=="152")
        with (SOURCE.parent/"tests/catalogue_proposal_gtin_link.sql").open() as fixture:
            links=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Proposal links preserve the submitted barcode",links.returncode==0)
        result=finish(start(migrations,153))
        check("v153 installs purchase orders",result[0]==0 and version()=="153")
        with (SOURCE.parent/"tests/purchase_orders.sql").open() as fixture:
            purchases=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Purchase orders enforce scoped partial receipts and replay",purchases.returncode==0)
        result=finish(start(migrations,154))
        check("v154 installs parcel quote approval",result[0]==0 and version()=="154")
        with (SOURCE.parent/"tests/parcel_quote_approval.sql").open() as fixture:
            approval=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Parcel quotes require current Customer consent before custody",approval.returncode==0)
        result=finish(start(migrations,155))
        check("v155 installs stock shipments",result[0]==0 and version()=="155")
        with (SOURCE.parent/"tests/stock_shipments.sql").open() as fixture:
            shipments=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Shipments preserve stock through arrival, return and loss",shipments.returncode==0)
        result=finish(start(migrations,156))
        check("v156 installs supplier directory",result[0]==0 and version()=="156")
        with (SOURCE.parent/"tests/purchase_suppliers.sql").open() as fixture:
            suppliers=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Supplier directory preserves purchase identity and active state",suppliers.returncode==0)
        result=finish(start(migrations,157))
        check("v157 installs vehicle maintenance",result[0]==0 and version()=="157")
        with (SOURCE.parent/"tests/vehicle_maintenance.sql").open() as fixture:
            maintenance=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Vehicle maintenance preserves authorization, snapshots and replay",maintenance.returncode==0)
        result=finish(start(migrations,158))
        check("v158 installs vehicle fuel reports",result[0]==0 and version()=="158")
        with (SOURCE.parent/"tests/vehicle_fuel_reports.sql").open() as fixture:
            fuel=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Fuel reports preserve quantities, authorization and replay",fuel.returncode==0)
        result=finish(start(migrations,159))
        check("v159 installs purchase batches",result[0]==0 and version()=="159")
        with (SOURCE.parent/"tests/purchase_batches.sql").open() as fixture:
            batches=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Purchase batches are atomic, scoped and replayable",batches.returncode==0)
        result=finish(start(migrations,160))
        check("v160 installs maintenance schedules",result[0]==0 and version()=="160")
        with (SOURCE.parent/"tests/maintenance_schedules.sql").open() as fixture:
            schedules=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Maintenance schedules enforce revision, completion and replay",schedules.returncode==0)
        result=finish(start(migrations,161))
        check("v161 installs private Captain maintenance reminders",result[0]==0 and version()=="161")
        with (SOURCE.parent/"tests/captain_maintenance_reminder.sql").open() as fixture:
            reminder=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Captain reminders are private, revisioned and recoverable",reminder.returncode==0)
        result=finish(start(migrations,162))
        check("v162 installs purchase lot trace",result[0]==0 and version()=="162")
        with (SOURCE.parent/"tests/purchase_lot_trace.sql").open() as fixture:
            lots=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Purchase lots preserve receipt identity, scope and rollback",lots.returncode==0)
        result=finish(start(migrations,163))
        check("v163 preserves purchase lot parent identity for branch receipts",result[0]==0 and version()=="163")
        with (SOURCE.parent/"tests/purchase_lot_branch.sql").open() as fixture:
            branch_lot=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Branch lot receipts preserve parent and location identities",branch_lot.returncode==0)
        result=finish(start(migrations,164))
        check("v164 installs purchase remainder cancellation",result[0]==0 and version()=="164")
        with (SOURCE.parent/"tests/purchase_order_cancellation.sql").open() as fixture:
            cancellation=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Purchase cancellation preserves receipts, scope and replay",cancellation.returncode==0)
        result=finish(start(migrations,165))
        check("v165 installs optional parcel quote deadlines",result[0]==0 and version()=="165")
        with (SOURCE.parent/"tests/parcel_quote_expiry.sql").open() as fixture:
            expiry=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Expired parcel quotes cannot be approved or assigned",expiry.returncode==0)
        result=finish(start(migrations,166))
        check("v166 exposes purchase batch cancellations",result[0]==0 and version()=="166")
        with (SOURCE.parent/"tests/purchase_batch_cancellations.sql").open() as fixture:
            batch_cancel=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Purchase batches preserve received and cancelled quantities",batch_cancel.returncode==0)
        result=finish(start(migrations,167))
        check("v167 installs purchase delivery rejections",result[0]==0 and version()=="167")
        with (SOURCE.parent/"tests/purchase_delivery_rejections.sql").open() as fixture:
            rejected=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Purchase rejections preserve stock, scope and replay",rejected.returncode==0)
        result=finish(start(migrations,168))
        check("v168 installs coupon schedule correction",result[0]==0 and version()=="168")
        with (SOURCE.parent/"tests/coupon_schedule_correction.sql").open() as fixture:
            schedule=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Coupon schedule correction preserves scope and historical redemption",schedule.returncode==0)
        result=finish(start(migrations,169))
        check("v169 installs store purchase lot search",result[0]==0 and version()=="169")
        with (SOURCE.parent/"tests/purchase_lot_search.sql").open() as fixture:
            lot_search=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=60)
        check("Purchase lot search scopes and paginates historical receipts",lot_search.returncode==0)
        result=finish(start(migrations,170))
        check("v170 installs stock lot allocation",result[0]==0 and version()=="170")
        with (SOURCE.parent/"tests/stock_lot_allocation.sql").open() as fixture:
            lot_allocation=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=60)
        check("Lot allocation preserves expiry, reservations, transfers, shipments and adjustments",lot_allocation.returncode==0)
        result=finish(start(migrations,171))
        check("v171 installs store marketing campaigns",result[0]==0 and version()=="171")
        with (SOURCE.parent/"tests/store_marketing_campaigns.sql").open() as fixture:
            marketing=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=60)
        check("Marketing campaigns enforce scope, consent, revision and order results",marketing.returncode==0)
        result=finish(start(migrations,172))
        check("v172 installs Operator order monitoring",result[0]==0 and version()=="172")
        with (SOURCE.parent/"tests/operator_order_monitor.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Operator monitor fixture:",result.stderr[-1200:],flush=True)
        check("Operator order monitor projects only authorized operational fields and current delivery stages",result.returncode==0)
        result=finish(start(migrations,173))
        check("v173 installs order-scoped Operator support",result[0]==0 and version()=="173")
        with (SOURCE.parent/"tests/operator_order_support.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Operator order support fixture:",result.stderr[-1200:],flush=True)
        check("Operator support filters exact orders and preserves authorization and pagination",result.returncode==0)
        result=finish(start(migrations,174))
        check("v174 installs indexed latest-message lookup",result[0]==0 and version()=="174")
        with (SOURCE.parent/"tests/operator_order_support.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Operator order support lookup fixture:",result.stderr[-1200:],flush=True)
        check("Indexed support lookup matches the general queue for every state and cursor",result.returncode==0)
        result=finish(start(migrations,175))
        check("v175 installs immutable Operator order item projection",result[0]==0 and version()=="175")
        with (SOURCE.parent/"tests/operator_order_items.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Operator order items fixture:",result.stderr[-1200:],flush=True)
        check("Operator order items preserve purchase snapshots and exclude private fields",result.returncode==0)
        result=finish(start(migrations,176))
        check("v176 installs authorized vehicle safety holds",result[0]==0 and version()=="176")
        with (SOURCE.parent/"tests/vehicle_safety_holds.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Vehicle safety holds fixture:",result.stderr[-1200:],flush=True)
        check("Vehicle safety holds enforce authorization, revision and dispatch eligibility",result.returncode==0)
        result=finish(start(migrations,177))
        check("v177 enforces vehicle safety holds in mobility and logistics",result[0]==0 and version()=="177")
        with (SOURCE.parent/"tests/transport_vehicle_safety_holds.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Transport vehicle safety holds fixture:",result.stderr[-1200:],flush=True)
        check("Transport vehicle safety holds block new ride and parcel acceptance",result.returncode==0)
        result=finish(start(migrations,178))
        check("v178 installs Merchant specific BTHWANI Captain selection",result[0]==0 and version()=="178")
        result=finish(start(migrations,179))
        check("v179 isolates targeted offers and safety-held captains on captain_board",result[0]==0 and version()=="179")
        result=finish(start(migrations,180))
        check("v180 exposes targeted flag on captain_board",result[0]==0 and version()=="180")
        with (SOURCE.parent/"tests/merchant_captain_selection.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Merchant captain selection fixture:",result.stderr[-1200:],flush=True)
        check("Merchant specific BTHWANI Captain selection enforces targeting, consent and board visibility",result.returncode==0)
        result=finish(start(migrations,181))
        check("v181 exposes withdrawn delivery in scoped Store orders",result[0]==0 and version()=="181")
        with (SOURCE.parent/"tests/merchant_captain_selection.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Store withdrawal recovery fixture:",result.stderr[-1200:],flush=True)
        check("Store withdrawal recovery preserves audience isolation and reoffer",result.returncode==0)
        result=finish(start(migrations,182))
        check("v182 binds targeted offer retries to the selected Captain",result[0]==0 and version()=="182")
        with (SOURCE.parent/"tests/merchant_captain_selection.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Targeted offer retry fixture:",result.stderr[-1200:],flush=True)
        check("Changed Captain retries conflict while identical retries replay",result.returncode==0)
        result=finish(start(migrations,183))
        check("v183 requires an existing delivery for automatic reoffer",result[0]==0 and version()=="183")
        with (SOURCE.parent/"tests/merchant_captain_selection.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Automatic reoffer fixture:",result.stderr[-1200:],flush=True)
        check("Automatic reoffer rejects missing delivery and preserves recovery",result.returncode==0)
        result=finish(start(migrations,184))
        check("v184 adds owner-scoped order stock review",result[0]==0 and version()=="184")
        with (SOURCE.parent/"tests/order_expired_lot_review.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Order stock review fixture:",result.stderr[-1200:],flush=True)
        check("Expired held lot review is scoped, read-only and excludes released lots",result.returncode==0)
        result=finish(start(migrations,185))
        check("v185 adds scoped bundle availability preview",result[0]==0 and version()=="185")
        with (SOURCE.parent/"tests/bundle_availability_preview.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Bundle availability fixture:",result.stderr[-1200:],flush=True)
        check("Bundle preview aggregates shared stock and excludes expired lots without writes",result.returncode==0)
        result=finish(start(migrations,186))
        check("v186 adds Store bundle recipes",result[0]==0 and version()=="186")
        with (SOURCE.parent/"tests/store_bundle_recipes.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Bundle recipe fixture:",result.stderr[-1200:],flush=True)
        check("Bundle recipes preserve scope, replay, revocation and inventory",result.returncode==0)
        verify_bundle_recipe_concurrency(name)
        check("Concurrent bundle recipe retries return one durable draft",True)
        result=finish(start(migrations,187))
        check("v187 adds bundle publication",result[0]==0 and version()=="187")
        with (SOURCE.parent/"tests/published_bundle_recipes.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Bundle publication fixture:",result.stderr[-1200:],flush=True)
        check("Bundle publication preserves scope, replay, shared stock and withdrawal",result.returncode==0)
        verify_publication(name)
        check("Concurrent publication rejects a stale revision",True)
        result=finish(start(migrations,188))
        check("v188 adds linked prepacked assembly movements",result[0]==0 and version()=="188")
        with (SOURCE.parent/"tests/prepacked_bundle_assembly.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Bundle assembly fixture:",result.stderr[-1200:],flush=True)
        check("Assembly consumes untracked shared stock once and preserves tracked lots",result.returncode==0)
        verify_assembly(name)
        check("Concurrent assemblies cannot consume the same stock twice",True)
        verify_assembly_checkout(name)
        check("Concurrent checkout reservations prevent assembly overselling",True)
        result=finish(start(migrations,189))
        check("v189 adds scoped shipment expiry review",result[0]==0 and version()=="189")
        result=finish(start(migrations,190))
        check("v190 adds customer service history pages",result[0]==0 and version()=="190")
        result=finish(start(migrations,191))
        check("v191 preserves descending customer history order",result[0]==0 and version()=="191")
        with (SOURCE.parent/"tests/customer_service_history.sql").open() as fixture:
            sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,check=True,stdout=sp.DEVNULL)
        check("customer service history paging and ownership",True)
        with (SOURCE.parent/"tests/shipment_expiry_review.sql").open() as fixture:
            result=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=60)
        if result.returncode: print("Shipment expiry fixture:",result.stderr[-1200:],flush=True)
        check("Shipment expiry review preserves scope, partial resolution and pagination",result.returncode==0)
        with (SOURCE.parent/"tests/parcel_delivery_proof_upgrade.sql").open() as fixture:
            sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,check=True,stdout=sp.DEVNULL)
        check("v191 preserves an in-transit parcel before proof migration",
              sql("SELECT count(*) FROM logistics.parcel_requests WHERE customer_person_id=97201 AND captain_person_id=97202 AND status='in_transit' AND revision=5")=="1")
        result=finish(start(migrations,192))
        if result[0]: print("Parcel proof migration diagnostic",result[2][-2000:],flush=True)
        check("v192 adds parcel delivery proof",result[0]==0 and version()=="192")
        check("v192 backfills proof for existing custody without changing terms or revision",
              sql("SELECT count(*) FROM logistics.parcel_requests WHERE customer_person_id=97201 AND captain_person_id=97202 AND status='in_transit' AND revision=5 AND quote_minor=100 AND quote_currency='YER' AND handoff_code ~ '^[0-9a-f]{8}$'")=="1")
        result=finish(start(migrations,193))
        check("v193 requires explicit parcel custody revisions",result[0]==0 and version()=="193")
        with (SOURCE.parent/"tests/parcel_delivery_proof.sql").open() as fixture:
            proof=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if proof.returncode: print("Parcel proof fixture:",proof.stderr[-1600:],flush=True)
        check("Parcel proof preserves custody, privacy, retry and replay",proof.returncode==0)
        result=finish(start(migrations,194))
        if result[0]: print("Parcel eligibility migration diagnostic",result[2][-2000:],flush=True)
        check("v194 restores safety and checks parcel service eligibility",result[0]==0 and version()=="194")
        result=finish(start(migrations,195))
        if result[0]: print("Parcel offer migration diagnostic",result[2][-2000:],flush=True)
        check("v195 filters unavailable parcel offers",result[0]==0 and version()=="195")
        result=finish(start(migrations,196))
        if result[0]: print("Parcel quote eligibility migration diagnostic",result[2][-2000:],flush=True)
        check("v196 revalidates service eligibility before quoting",result[0]==0 and version()=="196")
        result=finish(start(migrations,197))
        if result[0]: print("Ride eligibility migration diagnostic",result[2][-2000:],flush=True)
        check("v197 enforces ride offer and acceptance service eligibility",result[0]==0 and version()=="197")
        with (SOURCE.parent/"tests/ride_service_eligibility.sql").open() as fixture:
            ride_eligibility=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if ride_eligibility.returncode: print("Ride eligibility fixture:",ride_eligibility.stderr[-1600:],flush=True)
        check("Ride eligibility hides unavailable offers and preserves assigned custody",ride_eligibility.returncode==0)
        result=finish(start(migrations,198))
        if result[0]: print("Parcel exceptions migration diagnostic",result[2][-2000:],flush=True)
        check("v198 adds parcel delivery exception and return lifecycle",result[0]==0 and version()=="198")
        with (SOURCE.parent/"tests/parcel_delivery_exceptions.sql").open() as fixture:
            parcel_exceptions=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if parcel_exceptions.returncode: print("Parcel exceptions fixture:",parcel_exceptions.stderr[-1600:],flush=True)
        check("Parcel exception report, retry handoff rotation and return history use real PostgreSQL",parcel_exceptions.returncode==0)
        result=finish(start(migrations,199))
        if result[0]: print("Operator parcel exception migration diagnostic",result[2][-2000:],flush=True)
        check("v199 adds operator parcel exception resolution",result[0]==0 and version()=="199")
        with (SOURCE.parent/"tests/operator_parcel_exception_resolution.sql").open() as fixture:
            op_parcel_exceptions=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if op_parcel_exceptions.returncode: print("Operator parcel exception fixture:",op_parcel_exceptions.stderr[-1600:],flush=True)
        check("Operator parcel exception resolution preserves audit history in real PostgreSQL",op_parcel_exceptions.returncode==0)
        result=finish(start(migrations,200))
        if result[0]: print("Parcel payload attributes migration diagnostic",result[2][-2000:],flush=True)
        check("v200 adds parcel payload attributes",result[0]==0 and version()=="200")
        with (SOURCE.parent/"tests/parcel_payload_attributes.sql").open() as fixture:
            parcel_payload=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if parcel_payload.returncode: print("Parcel payload fixture:",parcel_payload.stderr[-1600:],flush=True)
        check("Parcel payload attributes preserve idempotency and offer privacy in real PostgreSQL",parcel_payload.returncode==0)
        result=finish(start(migrations,201))
        if result[0]: print("Parcel access and pins migration diagnostic",result[2][-2000:],flush=True)
        check("v201 adds parcel access details and pin coordinates",result[0]==0 and version()=="201")
        with (SOURCE.parent/"tests/parcel_access_and_pins.sql").open() as fixture:
            parcel_pins=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if parcel_pins.returncode: print("Parcel access and pins fixture:",parcel_pins.stderr[-1600:],flush=True)
        check("Parcel access details and pin coordinates enforce pairing, idempotency and offer privacy in real PostgreSQL",parcel_pins.returncode==0)
        result=finish(start(migrations,202))
        if result[0]: print("Ride access and pins migration diagnostic",result[2][-2000:],flush=True)
        check("v202 adds ride access details and pin coordinates",result[0]==0 and version()=="202")
        with (SOURCE.parent/"tests/ride_access_and_pins.sql").open() as fixture:
            ride_pins=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if ride_pins.returncode: print("Ride access and pins fixture:",ride_pins.stderr[-1600:],flush=True)
        check("Ride access details and pin coordinates enforce pairing, idempotency and offer privacy in real PostgreSQL",ride_pins.returncode==0)
        result=finish(start(migrations,203))
        if result[0]: print("Ride fare migration diagnostic",result[2][-2000:],flush=True)
        check("v203 requires approved ride fares before assignment",result[0]==0 and version()=="203")
        with (SOURCE.parent/"tests/ride_fare_approval.sql").open() as fixture:
            fare=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if fare.returncode: print("Ride fare fixture:",fare.stderr[-1600:],flush=True)
        check("Ride fare revisions, consent and offer privacy hold in PostgreSQL",fare.returncode==0)
        result=finish(start(migrations,204))
        if result[0]: print("Location revocation migration diagnostic",result[2][-2000:],flush=True)
        check("v204 fences revoked location sessions",result[0]==0 and version()=="204"
              and sql("SELECT NOT has_table_privilege('scope_runtime','fulfillment.location_session_revocations','SELECT,INSERT,UPDATE,DELETE')")=="t")
        with (SOURCE.parent/"tests/location_session_revocation.sql").open() as fixture:
            location=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if location.returncode: print("Location revocation fixture:",location.stderr[-1600:],flush=True)
        check("Delayed starts and stale stops cannot restore or erase another session",location.returncode==0)
        result=finish(start(migrations,205))
        if result[0]: print("Location bound migration diagnostic",result[2][-2000:],flush=True)
        check("v205 bounds location revocations",result[0]==0 and version()=="205")
        with (SOURCE.parent/"tests/parcel_service_eligibility.sql").open() as fixture:
            eligibility=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if eligibility.returncode: print("Parcel eligibility fixture:",eligibility.stderr[-1600:],flush=True)
        check("Parcel eligibility and safety revalidate before commitment",eligibility.returncode==0)
        # Observe acceptance waiting on a concurrent availability change.
        sql("""INSERT INTO identity.people(id) VALUES (96611),(96612),(96613);
            INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
              ('96611000-0000-4000-8000-000000000001',96611),
              ('96612000-0000-4000-8000-000000000001',96612),
              ('96613000-0000-4000-8000-000000000001',96613);
            INSERT INTO operators.operators(id,person_id,state) VALUES (96613,96613,'active');
            INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (96612,true,now()+interval '1 hour')""")
        customer="'96611000-0000-4000-8000-000000000001'::uuid"
        captain="'96612000-0000-4000-8000-000000000001'::uuid"
        operator="'96613000-0000-4000-8000-000000000001'::uuid"
        city=sql(f"SELECT geography.create_city({operator},'YE','Concurrency fixture')")
        area=sql(f"SELECT geography.create_service_area({operator},{city},'Concurrency area')")
        ride_id=int(json.loads(sql(f"SELECT mobility.request_ride({customer},{area},'pickup',{area},'dropoff','economy')"))["id"])
        parcel_id=int(json.loads(sql(f"SELECT logistics.create_parcel_request({customer},{area},'pickup',{area},'dropoff','recipient','parcel')"))["id"])
        sql(f"SELECT logistics.operator_update_parcel({parcel_id},1,'quoted',100,'YER','')")
        psql=["docker","exec","-i","-e","PGAPPNAME=bthwani-availability-stop",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"]
        stopping=sp.Popen(psql,stdin=sp.PIPE,stdout=sp.PIPE,stderr=sp.PIPE,text=True)
        accepting=None
        try:
            stopping.stdin.write(f"BEGIN; SELECT fulfillment.set_availability({captain},1,0);\n")
            stopping.stdin.flush()
            wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE application_name='bthwani-availability-stop' AND state='idle in transaction'")=="1")
            assertion=f"""DO $test$ BEGIN
              BEGIN PERFORM mobility.captain_transition_ride({captain},{ride_id},1,'accept');
                RAISE EXCEPTION 'ride accepted after stop'; EXCEPTION WHEN serialization_failure THEN NULL; END;
              BEGIN PERFORM logistics.captain_transition_parcel({captain},{parcel_id},2,'accept');
                RAISE EXCEPTION 'parcel accepted after stop'; EXCEPTION WHEN serialization_failure THEN NULL; END;
            END $test$;"""
            accept_command=psql.copy()
            accept_command[4]="PGAPPNAME=bthwani-availability-accept"
            accepting=sp.Popen([*accept_command,"-c",assertion],stdout=sp.PIPE,stderr=sp.PIPE,text=True)
            wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE application_name='bthwani-availability-accept' AND wait_event_type='Lock'")=="1")
            stopping.communicate("COMMIT;\n\\q\n",timeout=10)
            accepting.communicate(timeout=10)
            check("Concurrent stop serializes against ride and parcel acceptance",stopping.returncode==0 and accepting.returncode==0)
            check("Rejected concurrent acceptances leave both offers unassigned",
                  sql(f"SELECT status='requested' FROM mobility.rides WHERE id={ride_id}")=="t" and
                  sql(f"SELECT status='quoted' FROM logistics.parcel_requests WHERE id={parcel_id}")=="t")
        finally:
            for process in (stopping,accepting):
                if process and process.poll() is None:
                    process.kill()
                    process.communicate()
        result=finish(start(migrations,206))
        if result[0]: print("Ride rating migration diagnostic",result[2][-2000:],flush=True)
        check("v206 records bounded ride ratings",result[0]==0 and version()=="206")
        with (SOURCE.parent/"tests/ride_rating.sql").open() as fixture:
            rating=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if rating.returncode: print("Ride rating fixture:",rating.stderr[-1600:],flush=True)
        check("Ride ratings enforce ownership, completion and immutable replay",rating.returncode==0)

        result=finish(start(migrations,207))
        if result[0]: print("Customer qualification migration diagnostic",result[2][-2000:],flush=True)
        check("v207 installs verified Customer order qualification",result[0]==0 and version()=="207")
        with (SOURCE.parent/"tests/customer_order_qualification.sql").open() as fixture:
            qualification=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if qualification.returncode: print("Customer qualification fixture:",qualification.stderr[-1600:],flush=True)
        check("Qualification preserves verified payment, ownership and replay",qualification.returncode==0)
        with (SOURCE.parent/"tests/customer_order_qualification.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-v","qualification_concurrency=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Qualification concurrency fixture:",setup.stderr[-1600:],flush=True)
        check("Qualification concurrency fixture prepared in disposable database",setup.returncode==0)
        order="(SELECT id FROM commerce.orders WHERE customer_person_id=98101 AND status='completed')"
        store="(SELECT store_id FROM commerce.orders WHERE customer_person_id=98101 AND status='completed')"
        settle=f"SELECT finance.settle_completed_order(lpad('98102',32,'0')::uuid,{store},{order},500)"
        suspension="SELECT operators.set_merchant_state(lpad('98103',32,'0')::uuid,98102,'suspended')"
        account_lock=cash_writer("BEGIN; SELECT id FROM finance.accounts WHERE owner_type='platform' AND account_kind='escrow' AND currency='YER' FOR UPDATE; SELECT pg_sleep(8); COMMIT;")
        wait(lambda:sleeping()=="1")
        settlement=cash_writer(settle)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%finance.settle_completed_order%'")=="1")
        suspend=cash_writer(suspension)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%operators.set_merchant_state%'")=="1")
        check("Merchant suspension waits for authorized settlement",settlement.poll() is None and suspend.poll() is None)
        lock_result,settled,suspended=finish(account_lock),finish(settlement),finish(suspend)
        check("Settlement commits before suspension without duplicate postings",lock_result[0]==settled[0]==suspended[0]==0
              and int(settled[1].strip())>0 and suspended[1].strip()=="98102"
              and sql("SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_settle' AND reference_id="+order)=="1")
        check("Suspended Merchant cannot settle or replay a settlement",sql(settle)=="0")

        result=finish(start(migrations,208))
        if result[0]: print("Cash confirmation migration diagnostic",result[2][-2000:],flush=True)
        check("v208 installs cash confirmation",result[0]==0 and version()=="208")
        with (SOURCE.parent/"tests/cash_checkout_confirmation.sql").open() as fixture:
            confirmation=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if confirmation.returncode: print("Cash confirmation fixture:",confirmation.stderr[-2000:],flush=True)
        check("Cash confirmation denies unconfirmed creation and preserves replay",confirmation.returncode==0)
        with (SOURCE.parent/"tests/cash_checkout_confirmation.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-v","cash_confirmation_concurrency=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Cash confirmation concurrency fixture:",setup.stderr[-2000:],flush=True)
        check("Cash confirmation concurrency fixture prepared",setup.returncode==0)
        cash_subject="'94003000-0000-4000-8000-000000000001'::uuid"
        cash_request="'94003000-0000-4000-8000-000000000099'::uuid"
        cash_store="(SELECT store_id FROM commerce.orders WHERE request_id='94003000-0000-4000-8000-000000000011')"
        cash_item="(SELECT item_id FROM commerce.order_items WHERE order_id=(SELECT id FROM commerce.orders WHERE request_id='94003000-0000-4000-8000-000000000011') LIMIT 1)"
        create_cash=f"SELECT commerce.create_order_with_tender({cash_subject},{cash_store},{cash_request},ARRAY[{cash_item}],ARRAY[1],'delivery',(SELECT id FROM geography.service_areas WHERE name='منطقة اختيار النقد' LIMIT 1),'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true)"
        guarded=cash_writer(f"BEGIN; SELECT commerce.guard_checkout_attempt({cash_subject},{cash_request},'{{}}'); SELECT pg_sleep(4); {create_cash}; COMMIT;")
        wait(lambda:sleeping()=="1")
        direct=cash_writer(create_cash)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%commerce.create_order_with_tender%'")=="1")
        g,d=finish(guarded),finish(direct)
        if g[0] or d[0] or g[1].strip().splitlines()[-1:] != [d[1].strip()]:
            print("Cash concurrency diagnostics",g,d,flush=True)
        check("Concurrent guarded and direct cash requests share one order without deadlock",
              g[0]==d[0]==0 and g[1].strip().splitlines()[-1]==d[1].strip() and
              sql("SELECT count(*) FROM commerce.orders WHERE request_id='94003000-0000-4000-8000-000000000099'")=="1")

        result=finish(start(migrations,209))
        if result[0]: print("Synthetic wallet migration diagnostic",result[2][-2000:],flush=True)
        check("v209 installs synthetic wallet confirmation",result[0]==0 and version()=="209")
        with (SOURCE.parent/"tests/synthetic_wallet_confirmation.sql").open() as fixture:
            wallet_confirmation=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if wallet_confirmation.returncode: print("Synthetic wallet fixture:",wallet_confirmation.stderr[-2000:],flush=True)
        check("Synthetic wallet confirmation preserves evidence and balanced postings",wallet_confirmation.returncode==0)

        sql("INSERT INTO identity.people(id) VALUES (99301),(99302); "
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            "('99301000-0000-4000-8000-000000000001',99301); "
            "INSERT INTO operators.operators(id,person_id,state) VALUES (99301,99301,'active'); "
            "INSERT INTO finance.synthetic_customer_wallet_bindings VALUES "
            "('synthetic-a','99300000-0000-4000-8000-000000000001',99302)")
        synthetic_confirm = ("SELECT finance.reconcile_synthetic_topup("
            "'99301000-0000-4000-8000-000000000001','synthetic-a',"
            "'99300000-0000-4000-8000-000000000002','99300000-0000-4000-8000-000000000001',"
            "'confirmed','YER',1500,30,1470)")
        first_credit=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+synthetic_confirm+"; SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second_credit=cash_writer("SET ROLE scope_runtime; "+synthetic_confirm)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                        "AND wait_event_type='Lock' AND query LIKE '%finance.reconcile_synthetic_topup%'")=="1")
        first_result,second_result=finish(first_credit),finish(second_credit)
        check("Concurrent synthetic confirmations post one balanced journal",
              first_result[0]==second_result[0]==0 and
              sql("SELECT count(*) FROM finance.synthetic_topups WHERE provider='synthetic-a' "
                  "AND transfer_ref='99300000-0000-4000-8000-000000000002' AND status='confirmed'")=="1" and
              sql("SELECT balance_minor FROM finance.accounts WHERE owner_type='customer' "
                  "AND owner_id=99302 AND currency='YER' AND account_kind='available'")=="1500" and
              sql("SELECT sum(amount_minor) FROM finance.postings WHERE entry_id="
                  "(SELECT entry_id FROM finance.synthetic_topups WHERE provider='synthetic-a' "
                  "AND transfer_ref='99300000-0000-4000-8000-000000000002')")=="0")

        result=finish(start(migrations,210))
        if result[0]: print("Wallet ownership migration diagnostic",result[2][-2000:],flush=True)
        check("v210 installs synthetic wallet ownership review",result[0]==0 and version()=="210")
        with (SOURCE.parent/"tests/synthetic_wallet_ownership_change.sql").open() as fixture:
            ownership=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if ownership.returncode: print("Wallet ownership fixture:",ownership.stderr[-2000:],flush=True)
        check("Wallet ownership review preserves authority, versions and historical transfers",ownership.returncode==0)

        result=finish(start(migrations,211))
        if result[0]: print("Merchant wallet ownership migration diagnostic",result[2][-2000:],flush=True)
        check("v211 installs Merchant wallet ownership review",result[0]==0 and version()=="211")
        with (SOURCE.parent/"tests/synthetic_merchant_wallet_ownership_change.sql").open() as fixture:
            ownership=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if ownership.returncode: print("Merchant wallet ownership fixture:",ownership.stderr[-2000:],flush=True)
        check("Merchant wallet ownership preserves role authority and global identity",ownership.returncode==0)

        # Hold the suspension uncommitted while the request rechecks the
        # Merchant admission row under its Person lock.
        sql("INSERT INTO identity.people(id) VALUES (1999511); "
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            "('19995110-0000-4000-8000-000000000001',1999511); "
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (2999511,1999511,'active'); "
            "INSERT INTO finance.synthetic_merchant_wallet_bindings VALUES "
            "('synthetic-a','99590000-0000-4000-8000-000000000001',1999511,2999511); "
            "INSERT INTO finance.synthetic_merchant_wallet_versions VALUES "
            "(2999511,1999511,'synthetic-a',0,'99590000-0000-4000-8000-000000000001',NULL); "
            "INSERT INTO finance.synthetic_wallet_reviewers(person_id) VALUES (99301)")
        suspension=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "
            "SELECT operators.set_merchant_state('99301000-0000-4000-8000-000000000001',1999511,'suspended'); "
            "SELECT pg_sleep(4); COMMIT;")
        wait(lambda:sleeping()=="1")
        request=cash_writer("SET ROLE scope_runtime; SELECT finance.request_merchant_synthetic_wallet_change("
            "'19995110-0000-4000-8000-000000000001','99591000-0000-4000-8000-000000000001',"
            "'synthetic-a','99590000-0000-4000-8000-000000000002')")
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%request_merchant_synthetic_wallet_change%'")=="1")
        suspended,denied=finish(suspension),finish(request)
        check("Concurrent Merchant suspension denies wallet change without deadlock",
              suspended[0]==0 and denied[0]!=0 and "active merchant owner required" in denied[2] and
              sql("SELECT count(*) FROM finance.synthetic_merchant_wallet_change_requests WHERE merchant_id=2999511")=="0")

        sql("SELECT operators.set_merchant_state('99301000-0000-4000-8000-000000000001',1999511,'active'); "
            "SELECT finance.request_merchant_synthetic_wallet_change("
            "'19995110-0000-4000-8000-000000000001','99591000-0000-4000-8000-000000000001',"
            "'synthetic-a','99590000-0000-4000-8000-000000000002')")
        contention=cash_writer("BEGIN; INSERT INTO finance.synthetic_wallet_owners VALUES "
            "('synthetic-a','99590000-0000-4000-8000-000000000002',1999511,'merchant'); "
            "SELECT pg_sleep(4); ROLLBACK;")
        wait(lambda:sleeping()=="1")
        review=cash_writer("SET ROLE scope_runtime; SELECT finance.review_merchant_synthetic_wallet_change("
            "'99301000-0000-4000-8000-000000000001','99591000-0000-4000-8000-000000000001',"
            "'approved','verified','99592000-0000-4000-8000-000000000001',"
            "'19995110-0000-4000-8000-000000000001','synthetic-a',"
            "'99590000-0000-4000-8000-000000000002',clock_timestamp()+interval '1 second')")
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%review_merchant_synthetic_wallet_change%'")=="1")
        held,expired=finish(contention),finish(review)
        check("Wallet proof expiring during ownership contention cannot be approved",
              held[0]==0 and expired[0]!=0 and "expired" in expired[2] and
              sql("SELECT count(*) FROM finance.synthetic_merchant_wallet_change_decisions "
                  "WHERE request_id='99591000-0000-4000-8000-000000000001'")=="0")

        result=finish(start(migrations,212))
        if result[0]: print("Captain wallet ownership migration diagnostic",result[2][-2000:],flush=True)
        check("v212 installs Captain wallet ownership review",result[0]==0 and version()=="212")
        with (SOURCE.parent/"tests/synthetic_captain_wallet_ownership_change.sql").open() as fixture:
            ownership=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if ownership.returncode: print("Captain wallet ownership fixture:",ownership.stderr[-2000:],flush=True)
        check("Captain wallet ownership preserves role authority and global identity",ownership.returncode==0)

        sql("INSERT INTO identity.people(id) VALUES (1999611),(1999612); "
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            "('19996110-0000-4000-8000-000000000001',1999611),('19996120-0000-4000-8000-000000000001',1999612); "
            "INSERT INTO operators.operators(id,person_id,state) VALUES (1999611,1999611,'active'),(1999612,1999612,'active'); "
            "INSERT INTO finance.synthetic_wallet_reviewers(person_id) VALUES (1999611),(1999612); "
            "INSERT INTO finance.synthetic_customer_wallet_bindings VALUES ('synthetic-a','99611000-0000-4000-8000-000000000004',1999611); "
            "INSERT INTO fulfillment.captains(person_id,active) VALUES (1999612,true); "
            "INSERT INTO finance.synthetic_captain_wallet_bindings VALUES ('synthetic-a','99611000-0000-4000-8000-000000000001',1999612); "
            "INSERT INTO finance.synthetic_captain_wallet_versions(person_id,provider,version,wallet_ref) VALUES "
            "(1999612,'synthetic-a',0,'99611000-0000-4000-8000-000000000001'); "
            "SELECT finance.request_synthetic_wallet_change('19996110-0000-4000-8000-000000000001',"
            "'99612000-0000-4000-8000-000000000001','synthetic-a','99611000-0000-4000-8000-000000000002'); "
            "SELECT finance.request_captain_synthetic_wallet_change('19996120-0000-4000-8000-000000000001',"
            "'99612000-0000-4000-8000-000000000002','synthetic-a','99611000-0000-4000-8000-000000000003')")
        sql("INSERT INTO identity.people(id) VALUES (1999613); "
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ('19996130-0000-4000-8000-000000000001',1999613); "
            "INSERT INTO fulfillment.captains(person_id,active) VALUES (1999613,true); "
            "INSERT INTO finance.synthetic_captain_wallet_bindings VALUES ('synthetic-a','99611000-0000-4000-8000-000000000005',1999613); "
            "INSERT INTO finance.synthetic_captain_wallet_versions(person_id,provider,version,wallet_ref) VALUES "
            "(1999613,'synthetic-a',0,'99611000-0000-4000-8000-000000000005')")
        suspension=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; SELECT operators.set_captain_state("
            "'99301000-0000-4000-8000-000000000001',1999613,false); SELECT pg_sleep(4); COMMIT;")
        wait(lambda:sleeping()=="1")
        request=cash_writer("SET ROLE scope_runtime; SELECT finance.request_captain_synthetic_wallet_change("
            "'19996130-0000-4000-8000-000000000001','99612000-0000-4000-8000-000000000003',"
            "'synthetic-a','99611000-0000-4000-8000-000000000006')")
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%request_captain_synthetic_wallet_change%'")=="1")
        suspended,denied=finish(suspension),finish(request)
        check("Concurrent Captain suspension denies wallet changes without deadlock",
              suspended[0]==0 and denied[0]!=0 and "active captain required" in denied[2] and
              sql("SELECT count(*) FROM finance.synthetic_captain_wallet_change_requests WHERE person_id=1999613")=="0")
        customer_review=cash_writer("BEGIN; SELECT id FROM identity.people WHERE id=1999611 FOR NO KEY UPDATE; "
            "SELECT pg_sleep(3); SET LOCAL ROLE scope_runtime; SELECT finance.review_synthetic_wallet_change("
            "'19996120-0000-4000-8000-000000000001','99612000-0000-4000-8000-000000000001','approved','verified',"
            "'99613000-0000-4000-8000-000000000001','19996110-0000-4000-8000-000000000001','synthetic-a',"
            "'99611000-0000-4000-8000-000000000002',clock_timestamp()+interval '10 minutes'); COMMIT;")
        wait(lambda:sleeping()=="1")
        captain_review=cash_writer("BEGIN; SELECT id FROM identity.people WHERE id=1999612 FOR NO KEY UPDATE; "
            "SELECT pg_sleep(2); SET LOCAL ROLE scope_runtime; SELECT finance.review_captain_synthetic_wallet_change("
            "'19996110-0000-4000-8000-000000000001','99612000-0000-4000-8000-000000000002','approved','verified',"
            "'99613000-0000-4000-8000-000000000002','19996120-0000-4000-8000-000000000001','synthetic-a',"
            "'99611000-0000-4000-8000-000000000003',clock_timestamp()+interval '10 minutes'); COMMIT;")
        customer_result,captain_result=finish(customer_review),finish(captain_review)
        if customer_result[0] or captain_result[0]:
            print("Reciprocal review diagnostic:",customer_result[2][-1000:],captain_result[2][-1000:],flush=True)
        check("Reciprocal Customer and Captain reviews commit without blocking reviewer foreign keys",
              customer_result[0]==captain_result[0]==0 and
              sql("SELECT count(*) FROM finance.synthetic_wallet_proof_ids WHERE request_id IN "
                  "('99612000-0000-4000-8000-000000000001','99612000-0000-4000-8000-000000000002')")=="2")

        result=finish(start(migrations,213))
        if result[0]: print("Merchant payout migration diagnostic",result[2][-2000:],flush=True)
        check("v213 installs synthetic Merchant payouts",result[0]==0 and version()=="213")
        with (SOURCE.parent/"tests/synthetic_merchant_payouts.sql").open() as fixture:
            payout=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if payout.returncode: print("Merchant payout fixture:",payout.stderr[-2000:],flush=True)
        check("Merchant payout authority, destination and ledger invariants",payout.returncode==0)
        sql("INSERT INTO identity.people(id) VALUES (1999711); "
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            "('19997110-0000-4000-8000-000000000001',1999711); "
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (2999711,1999711,'active'); "
            "INSERT INTO finance.synthetic_merchant_wallet_bindings VALUES "
            "('synthetic-a','99711000-0000-4000-8000-000000000001',1999711,2999711); "
            "INSERT INTO finance.synthetic_merchant_wallet_versions VALUES "
            "(2999711,1999711,'synthetic-a',0,'99711000-0000-4000-8000-000000000001',NULL); "
            "SELECT finance.ensure_account('merchant',2999711,'available','YER'); "
            "UPDATE finance.accounts SET balance_minor=1000 WHERE owner_type='merchant' "
            "AND owner_id=2999711 AND account_kind='available' AND currency='YER'")
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; SELECT finance.request_merchant_synthetic_payout("
            "'19997110-0000-4000-8000-000000000001','99712000-0000-4000-8000-000000000001',"
            "'synthetic-a','YER',700,0); SELECT pg_sleep(4); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; SELECT finance.request_merchant_synthetic_payout("
            "'19997110-0000-4000-8000-000000000001','99712000-0000-4000-8000-000000000002',"
            "'synthetic-a','YER',700,0)")
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%request_merchant_synthetic_payout%'")=="1")
        r1,r2=finish(first),finish(second)
        check("Concurrent Merchant payouts cannot overdraw available funds",
              r1[0]==0 and r2[0]!=0 and "insufficient payout balance" in r2[2] and
              sql("SELECT balance_minor FROM finance.accounts WHERE owner_type='merchant' AND owner_id=2999711 "
                  "AND account_kind='available' AND currency='YER'")=="300" and
              sql("SELECT balance_minor FROM finance.accounts WHERE owner_type='merchant' AND owner_id=2999711 "
                  "AND account_kind='payout_escrow' AND currency='YER'")=="700" and
              sql("SELECT count(*) FROM finance.synthetic_merchant_payouts WHERE merchant_id=2999711")=="1")

        cancellation=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; SELECT finance.cancel_merchant_synthetic_payout("
            "'19997110-0000-4000-8000-000000000001','99712000-0000-4000-8000-000000000003'); "
            "SELECT pg_sleep(4); COMMIT;")
        wait(lambda:sleeping()=="1")
        delayed=cash_writer("SET ROLE scope_runtime; SELECT finance.request_merchant_synthetic_payout("
            "'19997110-0000-4000-8000-000000000001','99712000-0000-4000-8000-000000000003',"
            "'synthetic-a','YER',1,0)")
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%request_merchant_synthetic_payout%'")=="1")
        canceled,denied=finish(cancellation),finish(delayed)
        check("Canceled payout fences a delayed request without moving funds",
              canceled[0]==0 and denied[0]!=0 and "payout request canceled" in denied[2] and
              sql("SELECT count(*) FROM finance.synthetic_merchant_payouts "
                  "WHERE request_id='99712000-0000-4000-8000-000000000003'")=="0" and
              sql("SELECT balance_minor FROM finance.accounts WHERE owner_type='merchant' AND owner_id=2999711 "
                  "AND account_kind='available' AND currency='YER'")=="300")

        result=finish(start(migrations,214))
        if result[0]: print("Captain earnings migration diagnostic",result[2][-2000:],flush=True)
        check("v214 installs synthetic Captain earnings",result[0]==0 and version()=="214")
        with (SOURCE.parent/"tests/captain_synthetic_earnings.sql").open() as fixture:
            earnings=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if earnings.returncode: print("Captain earnings fixture:",earnings.stderr[-2000:],flush=True)
        check("Captain earnings preserve assignment, legacy review and ledger invariants",earnings.returncode==0)
        with (SOURCE.parent/"tests/captain_synthetic_earnings.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-v","earnings_concurrency=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Captain earnings concurrency fixture:",setup.stderr[-2000:],flush=True)
        check("Captain earnings concurrency fixture committed",setup.returncode==0)
        def earnings_claim(suffix):
            return ("SELECT fulfillment.transition('93804000-0000-4000-8000-000000000001',id,revision,'claim',NULL) "
                    "FROM commerce.orders WHERE request_id='93803000-0000-4000-8000-0000000000"+suffix+"';")
        first=cash_writer("BEGIN; "+earnings_claim("21")+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer(earnings_claim("22"))
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%fulfillment.transition%'")=="1")
        one,two=finish(first),finish(second)
        check("Concurrent COD assignments cannot reserve the same earned funds",
              one[0]==two[0]==0 and two[1].strip()=="-1" and
              sql("SELECT count(*) FROM finance.cod_reservations r JOIN commerce.orders o ON o.id=r.order_id "
                  "WHERE o.request_id IN ('93803000-0000-4000-8000-000000000021','93803000-0000-4000-8000-000000000022') "
                  "AND r.state='reserved'")=="1")
        sql("SELECT finance.ensure_account('captain',93805,'available','EUR'); "
            "SELECT finance.ensure_account('captain',93805,'earned','EUR')")
        credit=cash_writer("BEGIN; UPDATE finance.accounts SET balance_minor=9007199254740981 "
            "WHERE owner_type='captain' AND owner_id=93805 AND account_kind='available' AND currency='EUR'; "
            "SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        overflow=cash_writer("UPDATE finance.accounts SET balance_minor=11 WHERE owner_type='captain' "
            "AND owner_id=93805 AND account_kind='earned' AND currency='EUR';")
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%balance_minor=11%'")=="1")
        credited,rejected=finish(credit),finish(overflow)
        check("Concurrent funded and earned credits cannot exceed the combined safe range",
              credited[0]==0 and rejected[0]!=0 and "Combined Captain coverage exceeds" in rejected[2] and
              sql("SELECT balance_minor FROM finance.captain_coverage_totals WHERE captain_id=93805 AND currency='EUR'")=="9007199254740981")

        result=finish(start(migrations,215))
        if result[0]: print("Captain payout migration diagnostic",result[2][-2000:],flush=True)
        check("v215 installs shared synthetic Captain payouts",result[0]==0 and version()=="215")
        with (SOURCE.parent/"tests/captain_synthetic_payouts.sql").open() as fixture:
            payout=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if payout.returncode: print("Captain payout fixture:",payout.stderr[-2000:],flush=True)
        check("Captain payout preserves role scope, COD, capacity and ledger invariants",payout.returncode==0)
        with (SOURCE.parent/"tests/captain_synthetic_payouts.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-v","payout_concurrency=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Captain payout concurrency fixture:",setup.stderr[-2000:],flush=True)
        check("Captain payout concurrency fixture committed",setup.returncode==0)
        order_id,revision=sql("SELECT id::text||':'||revision::text FROM commerce.orders WHERE request_id="
            "'23940000-0000-4000-8000-000000000002'").split(":")
        captain_subject="'19993902-0000-4000-8000-000000000001'"
        operator_subject="'19993901-0000-4000-8000-000000000001'"
        payout_request="'23910000-0000-4000-8000-000000000001'"
        claim=f"SELECT fulfillment.act({captain_subject},{order_id},{revision},'claim',NULL);"
        payout=f"SELECT finance.request_captain_synthetic_payout({captain_subject},{payout_request},'synthetic-a','YER',700,0);"
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+payout+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+claim)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%fulfillment.act%'")=="1")
        one,two=finish(first),finish(second)
        check("Captain payout reservation fences concurrent COD assignment",one[0]==two[0]==0 and two[1].strip()=="-1")
        sql(f"SELECT finance.review_captain_synthetic_payout({operator_subject},{payout_request},'rejected','verified')")
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+claim+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+payout.replace(payout_request,"'23910000-0000-4000-8000-000000000009'"))
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%request_captain_synthetic_payout%'")=="1")
        one,two=finish(first),finish(second)
        check("COD reservation fences concurrent Captain payout",one[0]==0 and two[0]!=0 and "insufficient payout balance" in two[2])
        canceled="'23910000-0000-4000-8000-000000000010'"
        first=cash_writer(f"BEGIN; SET LOCAL ROLE scope_runtime; SELECT finance.cancel_captain_synthetic_payout({captain_subject},{canceled}); SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+payout.replace(payout_request,canceled))
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%request_captain_synthetic_payout%'")=="1")
        one,two=finish(first),finish(second)
        check("Captain payout cancellation fences delayed submission",one[0]==0 and two[0]!=0 and "payout request canceled" in two[2])

        result=finish(start(migrations,216))
        if result[0]: print("Inspected refund migration diagnostic",result[2][-2000:],flush=True)
        check("v216 installs bounded inspected wallet refunds",result[0]==0 and version()=="216")
        with (SOURCE.parent/"tests/inspected_wallet_refund.sql").open() as fixture:
            refund=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if refund.returncode: print("Inspected refund fixture:",refund.stderr[-2500:],flush=True)
        check("Inspected wallet refunds preserve authorization, evidence and ledger balances",refund.returncode==0)
        with (SOURCE.parent/"tests/inspected_wallet_refund.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-v","refund_concurrency=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Inspected refund concurrency fixture:",setup.stderr[-2500:],flush=True)
        check("Inspected refund concurrency fixture committed",setup.returncode==0)
        refund_item=sql("SELECT item_id FROM commerce.order_items WHERE order_id=19994011")
        refund_version=sql(f"SELECT finance.read_inspected_wallet_refund('19994001-0000-4000-8000-000000000001',19994011,{refund_item})->>'evidenceVersion'")
        refund_call=f"SELECT finance.refund_inspected_wallet_order('19994001-0000-4000-8000-000000000001',19994011,{refund_item},'24000000-0000-4000-8000-000000000001','{refund_version}','full_return_verified');"
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+refund_call+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+refund_call)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%refund_inspected_wallet_order%'")=="1")
        one,two=finish(first),finish(second)
        check("Concurrent identical refund retries share one durable posting",one[0]==two[0]==0 and
              sql("SELECT count(*) FROM finance.inspected_wallet_refunds WHERE order_id=19994011")=="1" and
              sql("SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_refund:19994011'")=="1")
        conflict=refund_call.replace("24000000-0000-4000-8000-000000000001","24000000-0000-4000-8000-000000000002")
        check("Conflicting refund intent cannot duplicate posting",sql(conflict)=="409")

        result=finish(start(migrations,217))
        if result[0]: print("Partial refund migration diagnostic",result[2][-2000:],flush=True)
        check("v217 installs proportional inspected wallet refunds",result[0]==0 and version()=="217")
        with (SOURCE.parent/"tests/partial_inspected_wallet_refund.sql").open() as fixture:
            partial=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if partial.returncode: print("Partial refund fixture:",partial.stderr[-2500:],flush=True)
        check("Partial refunds preserve quantity, authorization and original ledger shares",partial.returncode==0)
        with (SOURCE.parent/"tests/partial_inspected_wallet_refund.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-v","partial_refund_concurrency=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Partial refund concurrency fixture:",setup.stderr[-2500:],flush=True)
        check("Partial refund concurrency fixture committed",setup.returncode==0)
        partial_item=sql("SELECT item_id FROM commerce.order_items WHERE order_id=19995011")
        partial_version=sql(f"SELECT finance.read_partial_inspected_wallet_refund('19995001-0000-4000-8000-000000000001',19995011,{partial_item})->>'evidenceVersion'")
        partial_call=f"SELECT finance.refund_partial_inspected_wallet_order('19995001-0000-4000-8000-000000000001',19995011,{partial_item},'25000000-0000-4000-8000-000000000001','{partial_version}','partial_return_verified');"
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+partial_call+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+partial_call)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event_type='Lock' AND query LIKE '%refund_partial_inspected_wallet_order%'")=="1")
        one,two=finish(first),finish(second)
        check("Concurrent partial refund retries share one durable posting",one[0]==two[0]==0 and
              sql("SELECT count(*) FROM finance.partial_inspected_wallet_refunds WHERE order_id=19995011")=="1" and
              sql("SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='partial_order_refund:19995011'")=="1")
        conflict=partial_call.replace("25000000-0000-4000-8000-000000000001","25000000-0000-4000-8000-000000000002")
        check("Conflicting partial refund cannot duplicate posting",sql(conflict)=="409")

        result=finish(start(migrations,218))
        if result[0]: print("Multiline refund migration diagnostic",result[2][-2000:],flush=True)
        check("v218 preserves historical refunds and adds per-line evidence",result[0]==0 and version()=="218" and
              sql("SELECT count(*) FROM finance.partial_inspected_wallet_refunds WHERE order_id=19995011")=="1")
        with (SOURCE.parent/"tests/multiline_inspected_refunds.sql").open() as fixture:
            multiline=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if multiline.returncode: print("Multiline refund fixture:",multiline.stderr[-2500:],flush=True)
        check("Multiline refunds conserve original shares in both orders and at rounding boundaries",multiline.returncode==0)
        with (SOURCE.parent/"tests/multiline_inspected_refunds.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-v","multiline_concurrency=1",
                "-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Multiline concurrency fixture:",setup.stderr[-2500:],flush=True)
        check("Multiline concurrency fixture committed",setup.returncode==0)
        lines=sql("SELECT string_agg(item_id::text,',' ORDER BY item_id) FROM commerce.order_items WHERE order_id=19997021").split(',')
        versions=[sql(f"SELECT finance.read_partial_inspected_wallet_refund('19997001-0000-4000-8000-000000000001',19997021,{item})->>'evidenceVersion'") for item in lines]
        def multiline_call(index):
            return f"SELECT finance.refund_partial_inspected_wallet_order('19997001-0000-4000-8000-000000000001',19997021,{lines[index]},'26000000-0000-4000-8000-00000000000{index+1}','{versions[index]}','partial_return_verified');"
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+multiline_call(0)+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+multiline_call(1))
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%refund_partial_inspected_wallet_order%'")=="1")
        one,two=finish(first),finish(second)
        check("Concurrent refunds on distinct lines serialize and preserve the whole principal",one[0]==two[0]==0 and
              sql("SELECT count(*)||':'||sum(amount_minor) FROM finance.partial_inspected_wallet_refunds WHERE order_id=19997021")=="2:4008")

        result=finish(start(migrations,219))
        if result[0]: print("Expired hold migration diagnostic",result[2][-2000:],flush=True)
        check("v219 adds revision-bound expired hold replacement",result[0]==0 and version()=="219")
        with (SOURCE.parent/"tests/expired_held_lot_replacement.sql").open() as fixture:
            replacement=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if replacement.returncode: print("Expired hold replacement fixture:",replacement.stderr[-2500:],flush=True)
        check("Expired holds require eligible tracked stock and preserve replay and release",replacement.returncode==0)
        with (SOURCE.parent/"tests/expired_held_lot_concurrency.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Expired hold concurrency setup:",setup.stderr[-2500:],flush=True)
        check("Expired hold concurrency fixture committed",setup.returncode==0)
        replacement_store=sql("SELECT store_id FROM commerce.orders WHERE id=9691101")
        replace=f"SELECT commerce.transition_store_order('96912000-0000-4000-8000-000000000002',{replacement_store},9691101,1,'replace_expired_lots');"
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+replace+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+replace)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%replace_expired_lots%'")=="1")
        one,two=finish(first),finish(second)
        check("Concurrent replacement retries share one receipt and revision",one[0]==two[0]==0 and
              sql("SELECT count(*) FROM inventory.expired_hold_replacements WHERE order_id=9691101")=="1" and
              sql("SELECT revision FROM commerce.orders WHERE id=9691101")=="2")

        result=finish(start(migrations,220))
        if result[0]: print("Tracked assembly migration diagnostic",result[2][-2000:],flush=True)
        check("v220 supports dated tracked bundle assembly",result[0]==0 and version()=="220")
        with (SOURCE.parent/"tests/tracked_bundle_assembly.sql").open() as fixture:
            tracked=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if tracked.returncode: print("Tracked assembly fixture:",tracked.stderr[-2500:],flush=True)
        check("Tracked assembly preserves lot provenance, expiry, legacy replay and checkout",tracked.returncode==0)
        with (SOURCE.parent/"tests/tracked_bundle_concurrency.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Tracked assembly concurrency setup:",setup.stderr[-2500:],flush=True)
        check("Tracked assembly concurrency fixture committed",setup.returncode==0)
        assembly_recipe,assembly_store,assembly_output=sql("SELECT r.id||','||r.store_id||','||i.id FROM catalog.bundle_recipes r JOIN catalog.store_items i ON i.store_id=r.store_id AND i.unit='حزمة' WHERE r.name='تجميع متزامن'").split(',')
        assembly_call=f"SELECT inventory.assemble_bundle_with_lot('92401200-0000-4000-8000-000000000002',{assembly_store},'97000000-0000-4000-8000-000000000001','{assembly_recipe}',{assembly_output},2,'OUT');"
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+assembly_call+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+assembly_call.replace("000000000001","000000000002",1))
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%assemble_bundle_with_lot%'")=="1")
        one,two=finish(first),finish(second)
        check("Concurrent tracked assemblies cannot consume the same lots twice",one[0]==two[0]==0 and two[1].strip()=='409' and
              sql(f"SELECT count(*) FROM inventory.bundle_assemblies WHERE recipe_id='{assembly_recipe}'")=="1" and
              sql(f"SELECT sum(quantity) FROM inventory.stock_lot_balances WHERE stock_id=(SELECT stock_id FROM catalog.store_items WHERE id={assembly_output})")=="2")
        check("Tracked assembly retry returns its original receipt",json.loads(sql(assembly_call))==json.loads(one[1].splitlines()[0]))

        result=finish(start(migrations,221))
        if result[0]: print("Shipment lot migration diagnostic",result[2][-2000:],flush=True)
        check("v221 installs explicit shipment lot resolution",result[0]==0 and version()=="221")
        with (SOURCE.parent/"tests/shipment_lot_resolution.sql").open() as fixture:
            shipment_test=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if shipment_test.returncode: print("Shipment lot fixture:",shipment_test.stderr[-2500:],flush=True)
        check("Shipment lot selection preserves scope, provenance, ambiguity and replay",shipment_test.returncode==0)
        with (SOURCE.parent/"tests/shipment_lot_concurrency.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Shipment lot concurrency setup:",setup.stderr[-2500:],flush=True)
        check("Shipment lot concurrency fixture committed",setup.returncode==0)
        shipment_store,shipment_item,shipment_lot=sql("SELECT p.store_id||','||p.offer_id||','||b.lot_id FROM inventory.stock_shipments p JOIN inventory.shipment_lot_balances b ON b.shipment_id=p.id JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE p.id='92403100-0000-4000-8000-000000000010' AND l.code='B'").split(',')
        shipment_call=f"SELECT inventory.record_stock_shipment_lot('92403200-0000-4000-8000-000000000002',{shipment_store},{shipment_item},'92403100-0000-4000-8000-000000000011','92403100-0000-4000-8000-000000000010',NULL,NULL,'receive',2,'receive','{shipment_lot}',false);"
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+shipment_call+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+shipment_call.replace("000000000011","000000000012").replace("'receive',2,'receive'","'loss',2,'loss'"))
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%record_stock_shipment_lot%'")=="1")
        one,two=finish(first),finish(second)
        check("Concurrent shipment resolutions cannot consume the same lot twice",one[0]==two[0]==0 and two[1].strip()=='409' and
              sql(f"SELECT quantity FROM inventory.shipment_lot_balances WHERE shipment_id='92403100-0000-4000-8000-000000000010' AND lot_id='{shipment_lot}'")=="1")
        check("Shipment lot retry returns its original receipt",json.loads(sql(shipment_call))==json.loads(one[1].splitlines()[0]))

        result=finish(start(migrations,222))
        if result[0]: print("Lot count migration diagnostic",result[2][-2000:],flush=True)
        check("v222 installs allocation-specific stock counts",result[0]==0 and version()=="222")
        with (SOURCE.parent/"tests/lot_stock_counts.sql").open() as fixture:
            counted=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if counted.returncode: print("Lot count fixture:",counted.stderr[-2500:],flush=True)
        check("Lot counts preserve holds, custody, branch isolation, legacy replay and movement basis",counted.returncode==0)
        with (SOURCE.parent/"tests/lot_stock_count_concurrency.sql").open() as fixture:
            setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if setup.returncode: print("Lot count concurrency setup:",setup.stderr[-2500:],flush=True)
        check("Lot count concurrency fixture committed",setup.returncode==0)
        count_store,count_item,count_stock,count_lot,count_basis=sql("SELECT i.store_id||','||i.id||','||i.stock_id||','||l.id||','||(SELECT max(id) FROM inventory.movements WHERE stock_id=i.stock_id) FROM catalog.store_items i JOIN inventory.stock_lots l ON l.root_stock_id=i.stock_id JOIN merchants.store_owners o ON o.store_id=i.store_id JOIN merchants.merchants m ON m.id=o.merchant_id WHERE l.code='A' AND m.person_id=924072 ORDER BY i.id DESC LIMIT 1").split(',')
        count_call=f"SELECT inventory.count_stock_lot('92407200-0000-4000-8000-000000000002',{count_store},{count_item},'92407100-0000-4000-8000-000000000011','{count_stock}','{count_lot}',{count_basis},3);"
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+count_call+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+count_call.replace("000000000011","000000000012").replace(",3);",",4);"))
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%count_stock_lot%'")=="1")
        one,two=finish(first),finish(second)
        check("Concurrent lot counts fence stale movement revisions",one[0]==two[0]==0 and two[1].strip()=='409' and
              sql(f"SELECT count(*) FROM inventory.lot_counts WHERE stock_id='{count_stock}'")=="1")
        check("Lot count retries preserve the original receipt",json.loads(sql(count_call))==json.loads(one[1].splitlines()[0]))

        result=finish(start(migrations,223))
        check("v223 installs durable catalogue import jobs",result[0]==0 and version()=="223")
        with (SOURCE.parent/"tests/catalogue_import_jobs.sql").open() as fixture:
            imported=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if imported.returncode: print("Catalogue import fixture:",imported.stderr[-2500:],flush=True)
        check("Catalogue import jobs enforce authorization, replay, rejection and close fencing",imported.returncode==0)
        verify_catalogue_import_concurrency(sql,cash_writer,finish,wait,check,sleeping)

        result=finish(start(migrations,224))
        check("v224 extends catalogue imports with reviewed updates",result[0]==0 and version()=="224")
        previous_job=json.loads(sql("SELECT catalog.offer_import_job('92542000-0000-4000-8000-000000000001',"
            "(SELECT store_id FROM catalog.offer_import_jobs WHERE id='92542000-0000-4000-8000-000000000002'),"
            "'read',NULL,NULL,NULL)"))[0]
        check("v224 preserves previously approved creation jobs",previous_job["next"]==1 and
              "update" not in previous_job["commands"][0])
        with (SOURCE.parent/"tests/catalogue_import_updates.sql").open() as fixture:
            updated=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if updated.returncode: print("Catalogue update fixture:",updated.stderr[-2500:],flush=True)
        check("Catalogue import updates preserve revisions, ownership and tracked stock",updated.returncode==0)

        result=finish(start(migrations,225))
        if result[0]: print("Product category migration diagnostic:",result[2][-2500:],flush=True)
        check("v225 installs managed product categories",result[0]==0 and version()=="225")
        with (SOURCE.parent/"tests/product_categories.sql").open() as fixture:
            categorized=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if categorized.returncode: print("Product category fixture:",categorized.stderr[-2500:],flush=True)
        check("Product categories enforce ownership, replay, revision and retirement",categorized.returncode==0)

        sql("INSERT INTO identity.people(id) VALUES (92571); "
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ('92571000-0000-4000-8000-000000000001',92571); "
            "INSERT INTO operators.operators(id,person_id,state) VALUES (92571,92571,'active')")
        category_subject="92571000-0000-4000-8000-000000000001"
        category_payload='{"nameAr":"تصنيف التزامن","nameEn":"","aliases":[],"active":true}'
        category_id=json.loads(sql(f"SELECT catalog.manage_product_category('{category_subject}','create',0,gen_random_uuid(),NULL,'{category_payload}')"))["id"]
        category_product=json.loads(sql(f"SELECT catalog.save_shared_product('{category_subject}',0,0,'منتج التزامن للتصنيف','','قطعة','{{}}','')"))["productId"]
        assign_call=f"SELECT catalog.assign_product_category('{category_subject}',{category_product},1,{category_id});"
        retire_payload=category_payload.replace("true","false")
        retire_call=f"SELECT catalog.manage_product_category('{category_subject}','update',{category_id},NULL,1,'{retire_payload}');"
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+assign_call+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+retire_call)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%manage_product_category%'")=="1")
        one,two=finish(first),finish(second)
        check("Concurrent category retirement serializes with assignment",one[0]==two[0]==0 and
              sql(f"SELECT category_id||','||revision FROM catalog.shared_products WHERE id={category_product}")==f"{category_id},2" and
              sql(f"SELECT active FROM catalog.product_categories WHERE id={category_id}")=="f" and
              json.loads(sql(assign_call.replace(",1,",",2,")))["revision"]=="2")

        suspended=cash_writer("BEGIN; UPDATE operators.operators SET state='suspended' WHERE id=92571; SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        denied=cash_writer("SET ROLE scope_runtime; "+retire_call)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%manage_product_category%'")=="1")
        suspension,denial=finish(suspended),finish(denied)
        check("Concurrent Operator suspension denies category edits",suspension[0]==denial[0]==0 and
              denial[1].strip()=="" and sql(f"SELECT revision FROM catalog.product_categories WHERE id={category_id}")=="2")

        result=finish(start(migrations,226))
        if result[0]: print("Public category migration diagnostic:",result[2][-2500:],flush=True)
        check("v226 projects public product categories",result[0]==0 and version()=="226")
        with (SOURCE.parent/"tests/public_product_categories.sql").open() as fixture:
            public_categories=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if public_categories.returncode: print("Public category fixture:",public_categories.stderr[-2500:],flush=True)
        check("Public categories preserve publication, private scope, stock and retirement",public_categories.returncode==0)

        result=finish(start(migrations,227))
        if result[0]: print("Replenishment migration diagnostic:",result[2][-2500:],flush=True)
        check("v227 adds replenishment evidence",result[0]==0 and version()=="227")
        result=finish(start(migrations,228))
        if result[0]: print("Replenishment unit migration diagnostic:",result[2][-2500:],flush=True)
        check("v228 projects the unit epoch for stale review",result[0]==0 and version()=="228")
        result=finish(start(migrations,229))
        if result[0]: print("Reviewed purchase migration diagnostic:",result[2][-2500:],flush=True)
        check("v229 guards reviewed purchases against unit changes",result[0]==0 and version()=="229")
        result=finish(start(migrations,230))
        if result[0]: print("Purchase receipt migration diagnostic:",result[2][-2500:],flush=True)
        check("v230 guards receipts against prior unit periods",result[0]==0 and version()=="230")
        with (SOURCE.parent/"tests/replenishment_advice.sql").open() as fixture:
            replenishment=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if replenishment.returncode: print("Replenishment fixture:",replenishment.stderr[-2500:],flush=True)
        check("Replenishment respects stock, purchase and unit evidence",replenishment.returncode==0)

        verify_replenishment_concurrency(sql,cash_writer,finish,wait,sleeping,check)

        result=finish(start(migrations,231))
        if result[0]: print("Shipment unit migration diagnostic:",result[2][-2500:],flush=True)
        check("v231 returns catalogue conflicts for outstanding shipments",result[0]==0 and version()=="231")
        with (SOURCE.parent/"tests/shipment_unit_conflict.sql").open() as fixture:
            shipment_unit=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                stdin=fixture,capture_output=True,text=True,timeout=30)
        if shipment_unit.returncode: print("Shipment unit fixture:",shipment_unit.stderr[-2500:],flush=True)
        check("Shipment unit conflicts preserve stock, authorization and recovery",shipment_unit.returncode==0)
        verify_shipment_unit_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        prior_inventory=sql("SELECT (SELECT count(*) FROM inventory.stock)||','||(SELECT count(*) FROM inventory.movements)||','||(SELECT count(*) FROM inventory.bundle_assemblies)")
        result=finish(start(migrations,232))
        if result[0]: print("Branch bundle migration diagnostic:",result[2][-2500:],flush=True)
        check("v232 adds branch assembly without rewriting inventory",
              result[0]==0 and version()=="232" and prior_inventory==
              sql("SELECT (SELECT count(*) FROM inventory.stock)||','||(SELECT count(*) FROM inventory.movements)||','||(SELECT count(*) FROM inventory.bundle_assemblies)"))
        with (SOURCE.parent/"tests/branch_bundle_assembly.sql").open() as fixture:
            branch_bundle=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                                 stdin=fixture,capture_output=True,text=True)
        if branch_bundle.returncode: print("Branch bundle fixture:",branch_bundle.stderr[-2500:],flush=True)
        check("Branch bundle assembly preserves lot provenance, location and replay",branch_bundle.returncode==0)
        result=finish(start(migrations,233))
        if result[0]: print("Branch preview migration diagnostic:",result[2][-2500:],flush=True)
        check("v233 adds branch availability without rewriting stock",result[0]==0 and version()=="233")
        with (SOURCE.parent/"tests/branch_bundle_availability.sql").open() as fixture:
            branch_preview=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                                  stdin=fixture,capture_output=True,text=True)
        if branch_preview.returncode: print("Branch preview fixture:",branch_preview.stderr[-2500:],flush=True)
        check("Branch bundle preview respects shared stock, location and authorization",branch_preview.returncode==0)
        result=finish(start(migrations,234))
        if result[0]: print("Count approval migration diagnostic:",result[2][-2500:],flush=True)
        check("v234 installs count approval evidence",result[0]==0 and version()=="234")
        with (SOURCE.parent/"tests/count_discrepancy_evidence.sql").open() as fixture:
            approvals=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                             stdin=fixture,capture_output=True,text=True)
        if approvals.returncode: print("Count approval fixture:",approvals.stderr[-2500:],flush=True)
        check("Count approvals preserve scope, differences and historical replay",approvals.returncode==0)
        result=finish(start(migrations,235))
        if result[0]: print("Count history migration diagnostic:",result[2][-2500:],flush=True)
        check("v235 installs scoped count approval history",result[0]==0 and version()=="235")
        with (SOURCE.parent/"tests/count_approval_history.sql").open() as fixture:
            history=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                           stdin=fixture,capture_output=True,text=True)
        if history.returncode: print("Count history fixture:",history.stderr[-2500:],flush=True)
        check("Count history respects scope, shared stock and cursor pages",history.returncode==0)
        result=finish(start(migrations,236))
        if result[0]: print("Purchase receipt history migration diagnostic:",result[2][-2500:],flush=True)
        check("v236 installs scoped purchase receipt history",result[0]==0 and version()=="236")
        with (SOURCE.parent/"tests/purchase_receipt_history.sql").open() as fixture:
            receipts=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                            stdin=fixture,capture_output=True,text=True)
        if receipts.returncode: print("Purchase receipt history fixture:",receipts.stderr[-2500:],flush=True)
        check("Purchase receipt history respects scope, locations and cursor pages",receipts.returncode==0)





        result=finish(start(migrations,237))
        if result[0]: print("Fixed pack migration diagnostic:",result[2][-2500:],flush=True)
        check("v237 installs fixed sale packs",result[0]==0 and version()=="237")
        with (SOURCE.parent/"tests/fixed_sale_packs.sql").open() as fixture:
            packs=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                         stdin=fixture,capture_output=True,text=True)
        if packs.returncode: print("Fixed pack fixture:",packs.stderr[-2500:],flush=True)
        check("Fixed packs preserve exact quantities, identity and authorization",packs.returncode==0)

        result=finish(start(migrations,238))
        check("v238 installs expiry-aware transfer allocation",result[0]==0 and version()=="238")
        with (SOURCE.parent/"tests/expiry_transfer_allocation.sql").open() as fixture:
            expiry=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                          stdin=fixture,capture_output=True,text=True,timeout=60)
        if expiry.returncode: print("Expiry transfer fixture:",expiry.stderr[-2500:],flush=True)
        check("Transfers preserve eligible and expired lot identities",expiry.returncode==0)

        result=finish(start(migrations,239))
        check("v239 installs comparable pack prices",result[0]==0 and version()=="239")
        with (SOURCE.parent/"tests/comparable_pack_prices.sql").open() as fixture:
            comparison=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                              stdin=fixture,capture_output=True,text=True,timeout=60)
        if comparison.returncode: print("Comparable price fixture:",comparison.stderr[-2500:],flush=True)
        check("Comparable prices preserve exact amounts and legacy omission",comparison.returncode==0)

        result=finish(start(migrations,240))
        check("v240 installs independent marketplace consent",result[0]==0 and version()=="240")
        result=finish(start(migrations,241))
        check("v241 scopes Store banners to marketplace visibility",result[0]==0 and version()=="241")
        result=finish(start(migrations,242))
        check("v242 installs Store next-opening projection",result[0]==0 and version()=="242")
        result=finish(start(migrations,243))
        check("v243 shares Store schedule evaluation with previews",result[0]==0 and version()=="243")
        result=finish(start(migrations,244))
        check("v244 installs scoped Store area preview",result[0]==0 and version()=="244")
        result=finish(start(migrations,245))
        check("v245 shares branch pickup listing with previews",result[0]==0 and version()=="245")
        result=finish(start(migrations,246))
        check("v246 exposes eligible campaign details",result[0]==0 and version()=="246")
        with (SOURCE.parent/"tests/marketplace_consent.sql").open() as fixture:
            consent=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                           stdin=fixture,capture_output=True,text=True,timeout=60)
        if consent.returncode: print("Marketplace consent fixture:",consent.stderr[-2500:],flush=True)
        check("Marketplace consent preserves direct access and owner boundaries",consent.returncode==0)

        result=finish(start(migrations,247))
        if result[0]: print("Banner ordering migration diagnostic:",result[2][-2500:],flush=True)
        check("v247 installs atomic banner ordering",result[0]==0 and version()=="247")
        with (SOURCE.parent/"tests/banner_ordering.sql").open() as fixture:
            ordering=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                            stdin=fixture,capture_output=True,text=True,timeout=60)
        if ordering.returncode: print("Banner ordering fixture:",ordering.stderr[-2500:],flush=True)
        check("Banner ordering preserves content and rejects stale moves",ordering.returncode==0)

        result=finish(start(migrations,248))
        if result[0]: print("Banner scheduling migration diagnostic:",result[2][-2500:],flush=True)
        check("v248 installs banner publication windows",result[0]==0 and version()=="248")
        with (SOURCE.parent/"tests/banner_scheduling.sql").open() as fixture:
            scheduling=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                               stdin=fixture,capture_output=True,text=True,timeout=60)
        if scheduling.returncode: print("Banner scheduling fixture:",scheduling.stderr[-2500:],flush=True)
        check("Banner scheduling respects boundaries and revisions",scheduling.returncode==0)

        result=finish(start(migrations,249))
        if result[0]: print("Banner image migration diagnostic:",result[2][-2500:],flush=True)
        check("v249 installs controlled banner images",result[0]==0 and version()=="249")
        with (SOURCE.parent/"tests/banner_images.sql").open() as fixture:
            images=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                          stdin=fixture,capture_output=True,text=True,timeout=60)
        if images.returncode: print("Banner image fixture:",images.stderr[-2500:],flush=True)
        check("Banner images preserve publication and rights boundaries",images.returncode==0)

        result=finish(start(migrations,250))
        if result[0]: print("Banner offers migration diagnostic:",result[2][-2500:],flush=True)
        check("v250 installs illustrated banner pages",result[0]==0 and version()=="250")
        with (SOURCE.parent/"tests/banner_offers.sql").open() as fixture:
            offers=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                          stdin=fixture,capture_output=True,text=True,timeout=60)
        if offers.returncode: print("Banner offers fixture:",offers.stderr[-2500:],flush=True)
        check("Banner pages preserve eligibility and cursor",offers.returncode==0)

        # Legacy overlapping custody must survive the index rollout.
        with (SOURCE.parent/"tests/captain_assignment_setup.sql").open() as fixture:
            legacy_assignment=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                                    stdin=fixture,capture_output=True,text=True,timeout=60)
        if legacy_assignment.returncode: print("Legacy assignment fixture:",legacy_assignment.stderr[-2500:],flush=True)
        check("Legacy assignment fixture prepared",legacy_assignment.returncode==0)
        sql("UPDATE fulfillment.deliveries SET stage='assigned',captain_id=98414,offer_expires_at=NULL WHERE order_id IN (9841101,9841102)")
        result=finish(start(migrations,251))
        if result[0]: print("Captain assignment migration diagnostic:",result[2][-2500:],flush=True)
        check("v251 installs exclusive active Captain assignments",result[0]==0 and version()=="251" and
              sql("SELECT indisunique FROM pg_index WHERE indexrelid='fulfillment.captain_one_active_delivery_idx'::regclass")=="t")
        with (SOURCE.parent/"tests/captain_assignment_legacy.sql").open() as fixture:
            legacy_fence=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                                stdin=fixture,capture_output=True,text=True,timeout=60)
        if legacy_fence.returncode: print("Legacy assignment fence:",legacy_fence.stderr[-2500:],flush=True)
        check("Legacy custody survives and blocks new conflicting claims",legacy_fence.returncode==0)

        result=finish(start(migrations,252))
        if result[0]: print("Store section migration diagnostic:",result[2][-2500:],flush=True)
        check("v252 extends Store appearance without rewriting publications",result[0]==0 and version()=="252")
        with (SOURCE.parent/"tests/store_section_order.sql").open() as fixture:
            section_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                                 stdin=fixture,capture_output=True,text=True,timeout=30)
        if section_fixture.returncode: print("Store section fixture:",section_fixture.stderr[-2500:],flush=True)
        check("Store section ordering validates, scopes, publishes and restores",section_fixture.returncode==0)

        result=finish(start(migrations,253))
        if result[0]: print("Draft coupon migration diagnostic:",result[2][-2500:],flush=True)
        check("v253 shares coupon evaluation without changing stored terms",result[0]==0 and version()=="253")
        with (SOURCE.parent/"tests/draft_coupon_preview.sql").open() as fixture:
            preview_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                                   stdin=fixture,capture_output=True,text=True,timeout=30)
        if preview_fixture.returncode: print("Draft coupon fixture:",preview_fixture.stderr[-2500:],flush=True)
        check("Draft coupon preview preserves ownership, eligibility, exact amounts and no writes",preview_fixture.returncode==0)

        result=finish(start(migrations,254))
        if result[0]: print("Measured price migration diagnostic:",result[2][-2500:],flush=True)
        check("v254 shares exact measured prices with fixed pack creation",result[0]==0 and version()=="254")
        with (SOURCE.parent/"tests/exact_measured_prices.sql").open() as fixture:
            measured=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                           stdin=fixture,capture_output=True,text=True,timeout=30)
        if measured.returncode: print("Measured price fixture:",measured.stderr[-2500:],flush=True)
        check("Measured prices reject fractional minor units, invalid inputs and overflow",measured.returncode==0)

        result=finish(start(migrations,255))
        if result[0]: print("Order pack snapshot migration diagnostic:",result[2][-2500:],flush=True)
        check("v255 captures typed measurements without backfilling history",result[0]==0 and version()=="255")
        with (SOURCE.parent/"tests/order_pack_measurement_snapshots.sql").open() as fixture:
            snapshots=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                             stdin=fixture,capture_output=True,text=True,timeout=30)
        if snapshots.returncode: print("Order pack snapshot fixture:",snapshots.stderr[-2500:],flush=True)
        check("Order pack snapshots preserve scope, stock and legacy identity",snapshots.returncode==0)

        result=finish(start(migrations,256))
        if result[0]: print("Public catalogue lookup migration diagnostic:",result[2][-2500:],flush=True)
        check("v256 shares the public catalogue projection with bounded lookup",result[0]==0 and version()=="256")
        with (SOURCE.parent/"tests/public_catalogue_lookup.sql").open() as fixture:
            lookup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                          stdin=fixture,capture_output=True,text=True,timeout=30)
        if lookup.returncode: print("Public catalogue lookup fixture:",lookup.stderr[-2500:],flush=True)
        check("Public catalogue lookup preserves publication, scope and pagination",lookup.returncode==0)

        # Preserve an existing preview setting and historical order terms through
        # the policy authority migration without inventing publication evidence.
        result=finish(start(migrations,280))
        if result[0]: print("Pre-policy migration diagnostic:",result[2][-2500:],flush=True)
        check("v280 is ready for financial policy migration",result[0]==0 and version()=="280")
        sql("INSERT INTO merchants.stores(id,name) VALUES (99520,'Legacy commission fixture'); "
            "INSERT INTO finance.store_commissions(store_id,commission_bps) VALUES (99520,321);")
        previous_commissions=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY store_id) FROM finance.store_commissions x")
        previous_terms=sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id) FROM finance.order_commission_terms x")
        result=finish(start(migrations,301))
        if result[0]: print("Pre-shopping custody migration diagnostic:",result[2][-2500:],flush=True)
        check("v301 is ready for shopping custody migration",result[0]==0 and version()=="301")
        sql("INSERT INTO identity.people(id) VALUES (19999801),(19999802); "
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            "('19999801-0000-4000-8000-000000000001',19999801); "
            "INSERT INTO shopping.requests(customer_person_id,product_url,quantity,state,local_group_id,assigned_captain_person_id,revision) VALUES "
            "(19999801,'https://example.com/legacy-group',1,'grouped_assigned','old-group',19999802,7),"
            "(19999801,'https://example.com/legacy-delivered',1,'delivered','old-delivery',19999802,9);")
        # Apply all remaining product migrations before choosing probe versions.
        # Otherwise a new migration can collide with the synthetic lock probe.
        result=finish(start(migrations,316))
        check("v316 is ready for enterprise service retirement",result[0]==0 and version()=="316")
        verify_enterprise_service_retirement(sql,lambda target:finish(start(migrations,target)),version,check)
        result=finish(start(migrations))
        if result[0]: print("Current migration diagnostic:",result[2][-2500:],flush=True)
        expected=max(int(p.name.split("_",1)[0]) for p in SOURCE.glob("*.sql"))
        check("All current product migrations applied before lock probes",
              result[0]==0 and version()==str(expected))
        with (SOURCE.parent/"tests/central_product_taxonomy.sql").open() as fixture:
            taxonomy=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1",
                            "-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if taxonomy.returncode: print("Central taxonomy fixture:",taxonomy.stderr[-2500:],flush=True)
        check("Platform categories enforce ownership, hierarchy, assignment and discovery",taxonomy.returncode==0)
        with (SOURCE.parent/"tests/category_icon_library.sql").open() as fixture:
            icons=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1",
                          "-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if icons.returncode: print("Category icon fixture:",icons.stderr[-2500:],flush=True)
        check("Category icons enforce ownership, replay, visibility and category revisions",icons.returncode==0)
        sql("INSERT INTO identity.people(id) VALUES (92671); "
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ('92671000-0000-4000-8000-000000000001',92671); "
            "INSERT INTO operators.operators(id,person_id,state) VALUES (92671,92671,'active')")
        discovery_operator="92671000-0000-4000-8000-000000000001"
        verify_category_icon_concurrency(sql,cash_writer,finish,wait,sleeping,check,discovery_operator)
        with (SOURCE.parent/"tests/categorized_operator_products.sql").open() as fixture:
            categorized=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1",
                                "-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if categorized.returncode: print("Categorized product fixture:",categorized.stderr[-2500:],flush=True)
        check("Operator product creation enforces category, authorization and replay",categorized.returncode==0)
        verify_categorized_product_concurrency(sql,cash_writer,finish,wait,sleeping,check,discovery_operator)
        discovery_payload='{"nameAr":"تصنيف تزامن الظهور","destination":"stores","icon":"meat","sortOrder":9999,"active":true}'
        discovery_id=json.loads(sql(f"SELECT merchants.manage_discovery_category('{discovery_operator}',0,gen_random_uuid(),NULL,'{discovery_payload}')"))["id"]
        discovery_order=sql("SELECT jsonb_agg(jsonb_build_object('id',id,'revision',revision::text) ORDER BY sort_order DESC,id DESC) FROM merchants.discovery_categories")
        order_call=f"SELECT merchants.order_discovery_categories('{discovery_operator}','{discovery_order}');"
        edit_call=f"SELECT merchants.manage_discovery_category('{discovery_operator}',{discovery_id},NULL,1,'{discovery_payload.replace('9999','9998')}');"
        first=cash_writer("BEGIN; SET LOCAL ROLE scope_runtime; "+edit_call+" SELECT pg_sleep(3); COMMIT;")
        wait(lambda:sleeping()=="1")
        second=cash_writer("SET ROLE scope_runtime; "+order_call)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND wait_event_type='Lock' AND query LIKE '%order_discovery_categories%'")=="1")
        one,two=finish(first),finish(second)
        check("Concurrent discovery edits reject stale full-registry ordering",one[0]==two[0]==0 and two[1].strip()=="409" and
              sql(f"SELECT sort_order||','||revision FROM merchants.discovery_categories WHERE id={discovery_id}")=="9998,2")
        with (SOURCE.parent/"tests/enterprise_service_retirement.sql").open() as fixture:
            retirement=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1",
                              "-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if retirement.returncode: print("Retirement fixture:",retirement.stderr[-2500:],flush=True)
        check("Retirement preserves historical data and parcel quote privileges",retirement.returncode==0)
        with (SOURCE.parent/"tests/fulfillment_vehicle_claim.sql").open() as fixture:
            claim=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1",
                          "-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if claim.returncode: print("Vehicle claim fixture:",claim.stderr[-2500:],flush=True)
        check("Activated vehicle claim preserves offer, custody and receipt",claim.returncode==0)
        check("Shopping custody upgrade preserves historical evidence without asserting delivery",
              sql("SELECT count(*) FROM fulfillment.shopping_legacy_custody l JOIN shopping.requests r ON r.id=l.request_id "
                  "WHERE l.person_id=19999802 AND l.resolved_at IS NULL AND "
                  "((l.old_state='grouped_assigned' AND l.old_revision=7 AND r.state='group_assignment_unverified' AND r.revision=8) "
                  "OR (l.old_state='delivered' AND l.old_revision=9 AND r.state='delivery_unverified' AND r.revision=10))")=="2"
              and sql("SELECT count(*) FROM fulfillment.shopping_group_items WHERE request_id IN "
                      "(SELECT id FROM shopping.requests WHERE customer_person_id=19999801)")=="0")
        check("Financial policy upgrade preserves settings and historical terms without grants or invented receipts",
              sql("SELECT jsonb_agg(to_jsonb(x)-'revision' ORDER BY store_id) FROM finance.store_commissions x")==previous_commissions
              and sql("SELECT jsonb_agg(to_jsonb(x) ORDER BY order_id) FROM finance.order_commission_terms x")==previous_terms
              and sql("SELECT count(*) FROM finance.store_commission_publishers")=="0"
              and sql("SELECT count(*) FROM finance.store_commission_policy_receipts")=="0"
              and sql("SELECT revision FROM finance.store_commissions WHERE store_id=99520")=="1")
        with (SOURCE.parent/"tests/parcel_required_endpoint_pins.sql").open() as fixture:
            parcel_pins=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                               stdin=fixture,capture_output=True,text=True,timeout=30)
        if parcel_pins.returncode: print("Required parcel pin fixture:",parcel_pins.stderr[-2500:],flush=True)
        check("Required parcel pins preserve runtime scope, replay and historical readback",parcel_pins.returncode==0)
        for filename, description in (
            ("parcel_policy.sql", "Parcel policies preserve versioned eligibility and return authority"),
            ("financial_policy_authority.sql", "Financial policy requires current scoped authority and immutable receipts"),
            ("merchant_coupon_full_refund.sql", "Full coupon refunds preserve captured net, settlement, scope and replay"),
            ("catalogue_import_fixed_packs.sql", "Catalogue imports preserve explicit fixed packs, replay and order snapshots"),
            ("return_coupon_evidence.sql", "Coupon return attestations bind captured terms and reject unsupported partial refunds"),
            ("measured_sale_quantities.sql", "Measured and discrete offers preserve typed quantities, authority and compatibility"),
            ("measured_sale_lifecycle.sql", "Measured orders preserve exact stock, settlement and refund evidence"),
            ("store_performance_measured.sql", "Store performance sums measured physical quantities by offer"),
            ("order_payment_terms_fence.sql", "Order payments bind reviewed terms, identity and replay"),
            ("mixed_order_payment.sql", "Mixed payments preserve both sources, custody, settlement and scoped readback"),
            ("store_agreement_gap_readiness.sql", "Store checkout readiness and capture share effective agreement authority"),
            ("service_vehicle_registry.sql", "Vehicle registry preserves permanent identity, scoped review and legacy synchronization"),
            ("service_vehicle_assignment.sql", "Vehicle assignment enforces shared reservations, scoped holds, policies and activation fence"),
            ("shopping_site_policy.sql", "Shopping sites require independent publication authority and retain revisions"),
            ("shopping_runtime.sql", "Shopping replay, runtime access and current quote consent"),
            ("shopping_purchase_runtime.sql", "Shopping purchase intents preserve scoped evidence and reconciliation"),
            ("shopping_destination_runtime.sql", "Shopping destinations preserve privacy, consent and historical recovery"),
            ("shopping_hub_receipt_runtime.sql", "Shopping hub receipts preserve purchase evidence, authorization and replay"),
            ("shopping_vehicle_policy.sql", "Shopping vehicle policy preserves activation, document authority and shared reservations"),
            ("store_order_attention.sql", "Store order attention is scoped, bounded and ordered by actionable facts"),
            ("shopping_groups.sql", "Shopping groups preserve authorization, shared reservation and individual hub custody"),
            ("measured_procurement.sql", "Measured purchases preserve typed stock, receipt identity and authorization"),
        ):
            with (SOURCE.parent/"tests"/filename).open() as fixture:
                result=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                              stdin=fixture,capture_output=True,text=True,timeout=30)
            if result.returncode: print(filename+" fixture:",result.stderr[-2500:],flush=True)
            check(description,result.returncode==0)
        with (SOURCE.parent/"tests/marketplace_barcode_discovery.sql").open() as fixture:
            barcode=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                           stdin=fixture,capture_output=True,text=True,timeout=30)
        if barcode.returncode: print("Marketplace barcode fixture:",barcode.stderr[-2500:],flush=True)
        check("Current marketplace barcode projection respects consent and withdrawal",barcode.returncode==0)

        with (SOURCE.parent/"tests/marketplace_text_search.sql").open() as fixture:
            search=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                          stdin=fixture,capture_output=True,text=True,timeout=30)
        if search.returncode: print("Marketplace text fixture:",search.stderr[-2500:],flush=True)
        check("Marketplace text reaches all consenting Stores and preserves direct search scope",search.returncode==0)

        with (SOURCE.parent/"tests/marketplace_basket_comparison.sql").open() as fixture:
            basket=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                          stdin=fixture,capture_output=True,text=True,timeout=30)
        if basket.returncode: print("Marketplace basket fixture:",basket.stderr[-2500:],flush=True)
        check("Current marketplace basket respects exact offers and consent withdrawal",basket.returncode==0)

        with (SOURCE.parent/"tests/marketplace_basket_review.sql").open() as fixture:
            review=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                          stdin=fixture,capture_output=True,text=True,timeout=30)
        if review.returncode: print("Marketplace basket review fixture:",review.stderr[-2500:],flush=True)
        check("Marketplace basket review reports partial matches without exposing private offers",review.returncode==0)

        with (SOURCE.parent/"tests/location_revocation_bound.sql").open() as fixture:
            bound=sp.run(["docker","exec","-i",name,"psql","-X","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,capture_output=True,text=True,timeout=30)
        if bound.returncode: print("Location bound fixture:",bound.stderr[-1600:],flush=True)
        check("Location revocation limit fails closed without clearing a successor",bound.returncode==0)
        with (SOURCE.parent/"tests/customer_address_pins.sql").open() as fixture:
            pins=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                        stdin=fixture,capture_output=True,text=True,timeout=30)
        if pins.returncode: print("Address pin fixture:",pins.stderr[-2500:],flush=True)
        check("Customer address pins preserve ownership, revisions and changed-address safety",pins.returncode==0)
        with (SOURCE.parent/"tests/store_performance.sql").open() as fixture:
            performance_fixture=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Store performance scopes periods, currencies, ranking and empty stores",performance_fixture.returncode==0)
        with (SOURCE.parent/"tests/payment_hold_replay.sql").open() as fixture:
            hold=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                        stdin=fixture,capture_output=True,text=True,timeout=30)
        if hold.returncode: print("Payment hold replay fixture:",hold.stderr[-2500:],flush=True)
        check("Payment hold replay rejects released and settled holds",hold.returncode==0)
        with (SOURCE.parent/"tests/operator_store_ranking.sql").open() as fixture:
            ranking=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],
                           stdin=fixture,capture_output=True,text=True,timeout=30)
        if ranking.returncode: print("Operator store ranking fixture:",ranking.stderr[-2500:],flush=True)
        check("Operator store ranking does not compare amounts across currencies",ranking.returncode==0)

        verify_financial_policy_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        with (SOURCE.parent/"tests/merchant_coupon_full_refund.sql").open() as fixture:
            marketing_sources=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1",
                                     "-v","marketing_sources=1","-U","postgres","-d","stores"],
                                    stdin=fixture,capture_output=True,text=True,timeout=30)
        if marketing_sources.returncode: print("Marketing evidence fixture:",marketing_sources.stderr[-2500:],flush=True)
        check("Campaign links, return customers and platform revenue preserve scoped evidence",marketing_sources.returncode==0)
        with (SOURCE.parent/"tests/merchant_coupon_full_refund.sql").open() as fixture:
            coupon_setup=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1",
                                 "-v","coupon_refund_concurrency=1","-U","postgres","-d","stores"],
                                stdin=fixture,capture_output=True,text=True,timeout=30)
        if coupon_setup.returncode: print("Coupon refund concurrency fixture:",coupon_setup.stderr[-2500:],flush=True)
        check("Coupon refund concurrency fixture committed in disposable database",coupon_setup.returncode==0)
        verify_merchant_coupon_refund_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        verify_order_payment_terms_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        verify_mixed_order_payment_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        verify_fulfillment_actor_lock_order(sql,cash_writer,finish,wait,sleeping,check)
        verify_measured_order_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        verify_measured_procurement_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        sql("INSERT INTO shopping.sites(name,domain,active) VALUES ('Synthetic site','shopping.example',true) ON CONFLICT(domain) DO NOTHING")
        verify_shopping_replay_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        verify_shopping_purchase_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        verify_shopping_destination_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        verify_shopping_hub_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        verify_shopping_vehicle_policy_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        verify_shopping_group_concurrency(sql,cash_writer,finish,wait,sleeping,check)
        sql((P/"store_city_hours.sql").read_text())
        check("Store city hours binding, ownership, revision and order policies",True)

        latest=int(version())
        with (SOURCE.parent/"tests/private_catalogue_images.sql").open() as fixture:
            images=sp.run(["docker","exec","-i",name,"psql","-Xq","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"],stdin=fixture,timeout=30)
        check("Private catalogue images enforce Store access, rights and revision recovery",images.returncode==0)
        probe1,probe2=latest+1,latest+2
        # A slow transactional migration makes the contention window observable.
        (migrations/f"{probe1:05d}_lock_probe.sql").write_text("-- +goose Up\nCREATE TABLE public.lock_probe (id integer PRIMARY KEY);\nINSERT INTO public.lock_probe VALUES (1);\nSELECT pg_sleep(5);\n-- +goose Down\nDROP TABLE public.lock_probe;\n")
        start_time=time.monotonic()
        first=start(migrations)
        wait(lambda:locked()=="1" and sleeping()=="1")
        check("real PostgreSQL advisory lock held during first migration",version()==str(latest))
        second=start(migrations)
        wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() AND query LIKE '%pg_try_advisory_lock%'")=="1")
        check("second executor waits; uncommitted migration not visible",first.poll() is None and second.poll() is None and locked()=="1" and version()==str(latest) and sql("SELECT to_regclass('public.lock_probe') IS NULL")=="t")
        r1,r2=finish(first),finish(second)
        check("concurrent invocations both succeed; exactly one applies probe1",r1[0]==r2[0]==0 and sorted([r1[1].strip(),r2[1].strip()])==["MIGRATION_APPLIED_COUNT 0","MIGRATION_APPLIED_COUNT 1"])
        check("single probe1 history row and data effect",version()==str(probe1) and sql(f"SELECT count(*) FROM public.goose_db_version WHERE version_id={probe1} AND is_applied")=="1" and sql("SELECT count(*) FROM public.lock_probe")=="1" and locked()=="0")
        print("Concurrent migration seconds",round(time.monotonic()-start_time,3),flush=True)
        # Kill only the child process owned by this test, while its transaction is active.
        (migrations/f"{probe2:05d}_interrupt_probe.sql").write_text("-- +goose Up\nCREATE TABLE public.interrupt_probe (id integer PRIMARY KEY);\nINSERT INTO public.interrupt_probe VALUES (1);\nSELECT pg_sleep(6);\n-- +goose Down\nDROP TABLE public.interrupt_probe;\n")
        interrupted=start(migrations)
        wait(lambda:locked()=="1" and sleeping()=="1")
        check("interrupted executor is inside probe2 transaction",version()==str(probe1) and sql("SELECT to_regclass('public.interrupt_probe') IS NULL")=="t")
        t=time.monotonic()
        interrupted.kill()
        interrupted.communicate(timeout=15)
        wait(lambda:locked()=="0")
        check("client interruption releases native session lock and rolls back probe2",interrupted.returncode!=0 and version()==str(probe1) and sql("SELECT to_regclass('public.interrupt_probe') IS NULL")=="t")
        print("Interrupted lock release seconds",round(time.monotonic()-t,3),flush=True)
        retry=finish(start(migrations))
        check("retry applies same probe2 source exactly once",retry[0]==0 and "MIGRATION_APPLIED_COUNT 1" in retry[1] and version()==str(probe2) and sql(f"SELECT count(*) FROM public.goose_db_version WHERE version_id={probe2} AND is_applied")=="1" and sql("SELECT count(*) FROM public.interrupt_probe")=="1")
        again=finish(start(migrations))
        check("repeat is no-op and earlier data preserved",again[0]==0 and "MIGRATION_APPLIED_COUNT 0" in again[1] and sql("SELECT count(*) FROM merchants.stores WHERE id=30 AND name='Synthetic corrected store'")=="1" and locked()=="0")
        check("original migration files unchanged",baseline=={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in SOURCE.glob("*.sql")})
finally:
    for proc in children:
        if proc.poll() is None:
            proc.kill()
            proc.communicate(timeout=15)
    if owned:
        cmd("docker","rm","-f","-v",name)
        check("owned test container removed",not cmd("docker","ps","-a","--filter","name=^/"+name+"$","--format","{{.Names}}"))
        check("owned anonymous volumes removed",all(not cmd("docker","volume","ls","--filter","name=^"+v+"$","--format","{{.Name}}") for v in volumes))
print("RESULT",checks,"checks passed",flush=True)
