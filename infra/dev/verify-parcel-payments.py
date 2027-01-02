#!/usr/bin/env python3
"""Verify parcel wallet, custody and settlement in an isolated PostgreSQL database."""
import os
from pathlib import Path
import secrets
import subprocess
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from uuid import NAMESPACE_URL, uuid5

from docker_tests import disposable_postgres
from synthetic_accounts import provision_accounts

ROOT = Path(__file__).resolve().parents[2]
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"


def run(*args, **kwargs):
    result = subprocess.run(args, capture_output=True, text=True, **kwargs)
    if result.returncode:
        raise RuntimeError(result.stderr or result.stdout)
    return result.stdout.strip()


def main():
    password = secrets.token_hex(24)
    with tempfile.TemporaryDirectory(prefix="bthwani-parcel-pay-") as temporary:
        executor = str(Path(temporary) / "migrate")
        run("go", "build", "-mod=readonly", "-o", executor, ".", cwd=ROOT / "tools/locked-migrate")
        with disposable_postgres(IMAGE, password, "db-check") as name:
            deadline = time.monotonic() + 90
            while True:
                try:
                    run("docker", "exec", name, "pg_isready", "-h", "127.0.0.1", "-U", "postgres", "-d", "stores")
                    break
                except RuntimeError:
                    if time.monotonic() >= deadline:
                        raise
                    time.sleep(1)
            port = run("docker", "port", name, "5432/tcp")
            if not port.startswith("127.0.0.1:") or not port.removeprefix("127.0.0.1:").isdigit():
                raise RuntimeError("Unexpected database binding")

            def sql(statement):
                return run("docker", "exec", "-i", name, "psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1",
                           "-U", "postgres", "-d", "stores", input=statement)

            sql("CREATE ROLE scope_runtime LOGIN; CREATE ROLE identity_runtime LOGIN; "
                "REVOKE CONNECT ON DATABASE stores FROM PUBLIC; GRANT CONNECT ON DATABASE stores TO scope_runtime;")
            run(executor, str(ROOT / "backend/database/migrations"), "up",
                env={**os.environ, "BTHWANI_MIGRATION_DSN": f"postgres://postgres:{password}@{port}/stores?sslmode=disable"})
            subjects = provision_accounts({"customer", "merchant", "captain", "operator"}, Path(temporary),
                "synthetic-test-password", lambda email, _: uuid5(NAMESPACE_URL, email), sql)
            delivery = (ROOT / "infra/dev/demo/delivery.sql").read_text()
            for role, subject in subjects.items():
                delivery = delivery.replace("@" + role, str(subject))
            sql(delivery)
            sql("INSERT INTO finance.parcel_payment_policies(revision,captain_bps,scope) VALUES(1,8000,'synthetic_preview');")
            customer = subjects["customer"]
            sql("""UPDATE operators.operators SET state='active' WHERE person_id=7103;
              SELECT logistics.publish_parcel_policy(l.provider_subject,gen_random_uuid(),0,
                ARRAY['documents','clothing'],ARRAY['small'],5000,false,ARRAY['recipient_unavailable'])
              FROM identity.identity_links l WHERE l.person_id=7103;""")
            captain = subjects["captain"]
            sql(f"""DO $$ DECLARE op uuid; shift jsonb; rev bigint; BEGIN
              SELECT provider_subject INTO STRICT op FROM identity.identity_links WHERE person_id=7103;
              IF NOT fulfillment.captain_shift_allows_assignment(7102) THEN
               shift:=fulfillment.schedule_captain_shift(op,7102,clock_timestamp()-interval '1 hour',
                 clock_timestamp()+interval '8 hours','اختبار وصل لي');
               shift:=fulfillment.transition_captain_shift('{captain}',(shift->>'id')::bigint,1,'start');
               IF shift->>'state' IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'Shift failed'; END IF;
              END IF;
              SELECT availability_revision INTO STRICT rev FROM fulfillment.captains WHERE person_id=7102;
              PERFORM fulfillment.set_availability('{captain}',rev,240);
            END $$;""")
            # Use the public command for creation and quote acceptance.
            parcel = int(sql(f"""SELECT (logistics.create_parcel_request('{customer}',a.id,'أ',a.id,'ب','مستلم',
                'مستند',gen_random_uuid(),NULL,NULL,NULL,false,NULL,15,44,NULL,15,44)->>'id')::bigint
                FROM geography.service_areas a WHERE a.name='منطقة تجربة التوصيل';"""))
            sql(f"SELECT logistics.operator_update_parcel_expiry({parcel},1,'quoted',1000,'YER','',NULL,'documents','small',100,false);")
            approve = f"SELECT logistics.approve_customer_parcel_quote('{customer}',{parcel},2)->>'paymentStatus';"
            with ThreadPoolExecutor(max_workers=2) as pool:
                results = list(pool.map(sql, [approve, approve]))
            if results != ["held", "held"]:
                raise AssertionError(f"Approval replay: {results}")
            if sql(f"SELECT count(*) FROM finance.parcel_payments WHERE parcel_id={parcel};") != "1":
                raise AssertionError("Duplicate payment")
            offer = sql(f"SELECT x->>'captainEarningsMinor' FROM jsonb_array_elements(logistics.captain_list_parcels('{captain}')) x WHERE (x->>'id')::bigint={parcel};")
            if offer != "800":
                raise AssertionError("Captain offer does not show the captured earnings")
            if sql(f"SELECT logistics.captain_transition_parcel('{captain}',{parcel},3,'accept')->>'status';") != "accepted":
                raise AssertionError("Captain could not accept the paid parcel")
            if sql(f"SELECT logistics.captain_transition_parcel('{captain}',{parcel},4,'pickup')->>'status';") != "in_transit":
                raise AssertionError("Captain could not record pickup")
            revision, proof = sql(f"SELECT revision||'|'||handoff_code FROM logistics.parcel_requests WHERE id={parcel};").split("|")
            rejected = sql(f"SELECT logistics.confirm_customer_parcel_delivery('{customer}',{parcel},{revision},'00000000')->>'proofRejected';")
            if rejected != "true":
                raise AssertionError("Invalid proof accepted")
            sql(f"UPDATE logistics.parcel_requests SET proof_retry_after=NULL WHERE id={parcel};")
            confirm = f"SELECT logistics.confirm_customer_parcel_delivery('{customer}',{parcel},{revision},'{proof}')->>'paymentStatus';"
            if sql(confirm) != "settled" or sql(confirm) != "settled":
                raise AssertionError("Delivery or replay failed")
            if sql(f"""SELECT p.captain_minor=800 AND r.outcome='settled'
              AND (SELECT sum(x.amount_minor) FROM finance.postings x WHERE x.entry_id=r.entry_id)=0
              FROM finance.parcel_payments p JOIN finance.parcel_payment_results r USING(parcel_id)
              WHERE p.parcel_id={parcel};""") != "t":
                raise AssertionError("Settlement does not balance")
            second = int(sql(f"""SELECT (logistics.create_parcel_request('{customer}',a.id,'أ',a.id,'ب','مستلم',
                'ملابس',gen_random_uuid(),NULL,NULL,NULL,false,NULL,15,44,NULL,15,44)->>'id')::bigint
                FROM geography.service_areas a WHERE a.name='منطقة تجربة التوصيل';"""))
            sql(f"SELECT logistics.operator_update_parcel_expiry({second},1,'quoted',1000,'YER','',NULL,'documents','small',100,false);")
            sql(f"SELECT logistics.approve_customer_parcel_quote('{customer}',{second},2);")
            if sql(f"SELECT logistics.cancel_customer_parcel('{customer}',{second},3)->>'paymentStatus';") != "refunded":
                raise AssertionError("Cancellation did not refund")
            if sql(f"SELECT count(*) FROM finance.parcel_payment_results WHERE parcel_id={second};") != "1":
                raise AssertionError("Duplicate refund")
            returned = int(sql(f"""SELECT (logistics.create_parcel_request('{customer}',a.id,'أ',a.id,'ب','مستلم',
                'مستند',gen_random_uuid(),NULL,NULL,NULL,false,NULL,15,44,NULL,15,44)->>'id')::bigint
                FROM geography.service_areas a WHERE a.name='منطقة تجربة التوصيل';"""))
            sql(f"SELECT logistics.operator_update_parcel_expiry({returned},1,'quoted',1000,'YER','',NULL,'documents','small',100,false);")
            sql(f"SELECT logistics.approve_customer_parcel_quote('{customer}',{returned},2);")
            sql(f"SELECT logistics.captain_transition_parcel('{captain}',{returned},3,'accept');")
            sql(f"SELECT logistics.captain_transition_parcel('{captain}',{returned},4,'pickup');")
            sql(f"SELECT logistics.captain_report_parcel_exception('{captain}',{returned},5,'recipient_unavailable','');")
            if sql(f"SELECT logistics.captain_transition_parcel('{captain}',{returned},6,'mark_returned')->>'paymentStatus';") != "refunded":
                raise AssertionError("Return did not refund")
            if sql(f"SELECT captain_id IS NULL AND outcome='refunded' FROM finance.parcel_payment_results WHERE parcel_id={returned};") != "t":
                raise AssertionError("Return incorrectly paid the Captain")
            third = int(sql(f"""SELECT (logistics.create_parcel_request('{customer}',a.id,'أ',a.id,'ب','مستلم',
                'مستند',gen_random_uuid(),NULL,NULL,NULL,false,NULL,15,44,NULL,15,44)->>'id')::bigint
                FROM geography.service_areas a WHERE a.name='منطقة تجربة التوصيل';"""))
            sql(f"SELECT logistics.operator_update_parcel_expiry({third},1,'quoted',900000000,'YER','',NULL,'documents','small',100,false);")
            try:
                sql(f"SELECT logistics.approve_customer_parcel_quote('{customer}',{third},2);")
            except RuntimeError as error:
                if "Insufficient parcel balance" not in str(error):
                    raise
            else:
                raise AssertionError("Insufficient balance accepted")
            if sql(f"SELECT count(*) FROM finance.parcel_payments WHERE parcel_id={third};") != "0":
                raise AssertionError("Rejected payment persisted")
            if sql(f"SELECT status||'|'||revision FROM logistics.parcel_requests WHERE id={third};") != "quoted|2":
                raise AssertionError("Rejected approval changed request")
    print("Parcel wallet approval, replay, proof, settlement, refund and insufficient balance verified.")


if __name__ == "__main__":
    main()
