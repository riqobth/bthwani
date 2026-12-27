"""Isolated PostgreSQL verification for Merchant targeted Store offers, stale selection, fallback and claim binding (specs/313-vehicle-assignment)."""
import json
import os
import secrets
import subprocess as sp
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
TOOL = ROOT / "tools/locked-migrate/locked-migrate"
MIGRATIONS = ROOT / "backend/database/migrations"

name = "bthwani-va-toffer-" + secrets.token_hex(5)
password = secrets.token_hex(16)
volumes = []
checks = 0


def check(label, condition, detail=""):
    global checks
    if not condition:
        raise AssertionError(f"{label}: {detail}" if detail else label)
    checks += 1
    print(f"PASS {label}", flush=True)


def cmd(*args, timeout=60, env=None):
    r = sp.run(args, capture_output=True, text=True, timeout=timeout, env=env)
    if r.returncode != 0:
        raise RuntimeError(f"command failed ({r.returncode}): {args}\nstdout:{r.stdout}\nstderr:{r.stderr}")
    return r.stdout.strip()


def sql(query):
    return cmd("docker", "exec", name, "psql", "-X", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "stores", "-At", "-c", query)


def sql_result(query):
    return sp.run(
        ["docker", "exec", name, "psql", "-X", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "stores", "-At", "-c", query],
        capture_output=True,
        text=True,
        timeout=30,
    )


def wait(fn, seconds=60):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        try:
            fn()
            return
        except Exception:
            time.sleep(0.25)
    raise RuntimeError("timed out waiting for postgres")


def main():
    global volumes
    started = time.monotonic()
    try:
        cmd("docker", "run", "-d", "--name", name, "-p", "127.0.0.1::5432",
            "-e", "POSTGRES_PASSWORD=" + password, "-e", "POSTGRES_DB=stores", IMAGE)
        inspected = json.loads(cmd("docker", "inspect", name))[0]
        volumes = [m["Name"] for m in inspected["Mounts"] if m["Type"] == "volume"]
        wait(lambda: cmd("docker", "exec", name, "pg_isready", "-h", "127.0.0.1", "-U", "postgres", "-d", "stores"))
        port = int(cmd("docker", "port", name, "5432/tcp").removeprefix("127.0.0.1:"))
        sql("CREATE ROLE scope_runtime LOGIN PASSWORD '" + secrets.token_hex(24) + "'")

        env = os.environ.copy()
        env["BTHWANI_MIGRATION_DSN"] = f"postgres://postgres:{password}@127.0.0.1:{port}/stores?sslmode=disable"
        cmd(str(TOOL), str(MIGRATIONS), "up", timeout=300, env=env)
        check("Migrations applied cleanly through 00279", int(sql("SELECT max(version_id) FROM public.goose_db_version WHERE is_applied")) >= 279)
        check("Runtime cannot invoke the internal transition", sql(
            "SELECT NOT has_function_privilege('scope_runtime',"
            "'fulfillment.transition_with_vehicle(uuid,bigint,bigint,text,bigint,bigint,bigint,bigint)','EXECUTE');"
        ) == "t")

        cust_sub = "99601000-0000-4000-8000-000000000001"
        merch_sub = "99602000-0000-4000-8000-000000000001"
        op_sub = "99603000-0000-4000-8000-000000000001"
        cap_a_sub = "99604000-0000-4000-8000-000000000001"
        cap_b_sub = "99605000-0000-4000-8000-000000000001"

        # Seed store, actors, order, policies, and activation gate.
        store_id = int(sql(f"""
            INSERT INTO identity.people(id) VALUES (99601),(99602),(99603),(99604),(99605);
            INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
              ('{cust_sub}',99601),('{merch_sub}',99602),('{op_sub}',99603),('{cap_a_sub}',99604),('{cap_b_sub}',99605);
            INSERT INTO merchants.merchants(id,person_id,state) VALUES (99602,99602,'active');
            INSERT INTO operators.operators(id,person_id,state) VALUES (99603,99603,'active');
            INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
              (99604,true,clock_timestamp()+interval '2 hours'),
              (99605,true,clock_timestamp()+interval '2 hours');
            INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label,active) VALUES ('to_auth','TO Auth',true);
            INSERT INTO fulfillment.vehicle_registry_reviewers(person_id,active) VALUES (99603,true);
            INSERT INTO fulfillment.vehicle_policy_publishers(person_id,active) VALUES (99603,true);
            INSERT INTO fulfillment.vehicle_assignment_operators(person_id,active) VALUES (99603,true);
            SELECT fulfillment.publish_vehicle_service_policy('{op_sub}','99620000-0000-4000-8000-000000000001','store',0,
              '{{"vehicleTypes":["car","motorcycle"],"documents":[],"timeZone":"UTC"}}'::jsonb);
            SELECT fulfillment.publish_vehicle_service_policy('{op_sub}','99620000-0000-4000-8000-000000000002','ride',0,
              '{{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC","rideClasses":{{"economy":["car"]}}}}'::jsonb);
            SELECT fulfillment.publish_vehicle_service_policy('{op_sub}','99620000-0000-4000-8000-000000000003','parcel',0,
              '{{"vehicleTypes":["car","motorcycle"],"documents":[],"timeZone":"UTC"}}'::jsonb);
            SELECT fulfillment.activate_vehicle_assignment('{op_sub}','99620000-0000-4000-8000-000000000004',1);
            DO $$
            DECLARE s bigint; c bigint; a bigint;
            BEGIN
              c := geography.create_city('{op_sub}','YE','مدينة العرض');
              a := geography.create_service_area('{op_sub}',c,'منطقة العرض');
              s := merchants.create_draft('{merch_sub}',gen_random_uuid(),'متجر العرض');
              PERFORM merchants.save_categorized_draft('{merch_sub}',s,1,'متجر العرض','عدن','شارع',(SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'),'submitted');
              PERFORM merchants.review_submission('{op_sub}',s,2,'publish','');
              INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,
                handover_method,delivery_source,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name)
              VALUES (9961001,gen_random_uuid(),99601,s,'ready','YER',1000,'delivery','bthwani',a,'مدينة العرض','منطقة العرض','شارع','مستلم');
              INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor)
              VALUES (9961001,'order_hold:9961001','order_hold',9961001,'YER',1000);
            END;
            $$;
            SELECT store_id FROM commerce.orders WHERE id=9961001;
        """).splitlines()[-1])

        # Register two verified vehicles for Captain A; select V1 (sel_rev = 1).
        v1_id = int(sql(f"""
            WITH reg AS (
              SELECT fulfillment.register_vehicle('{cap_a_sub}','99630000-0000-4000-8000-000000000001','car','TO-101','Sedan','white') AS j
            )
            SELECT (fulfillment.review_registered_vehicle('{op_sub}','99630000-0000-4000-8000-000000000002',
              (j->>'id')::bigint,(j->>'revision')::bigint,'verified','ok','to_auth','TOREF101',NULL)->>'id')::bigint FROM reg;
        """))
        v2_id = int(sql(f"""
            WITH reg AS (
              SELECT fulfillment.register_vehicle('{cap_a_sub}','99630000-0000-4000-8000-000000000003','motorcycle','TO-202','Bike','black') AS j
            )
            SELECT (fulfillment.review_registered_vehicle('{op_sub}','99630000-0000-4000-8000-000000000004',
              (j->>'id')::bigint,(j->>'revision')::bigint,'verified','ok','to_auth','TOREF202',NULL)->>'id')::bigint FROM reg;
        """))
        sel1_rev = int(sql(f"""
            SELECT (fulfillment.select_registered_vehicle('{cap_a_sub}','99630000-0000-4000-8000-000000000005',{v1_id},0)->>'revision')::bigint;
        """))

        # 1. Merchant sends targeted offer to Captain A -> snapshots (V1, sel1_rev, 1).
        rev = int(sql(f"SELECT fulfillment.offer_to_bthwani_captain('{merch_sub}',{store_id},9961001,1,99604);"))
        check("Targeted offer issued cleanly", rev > 1, f"rev={rev}")
        snap = sql("SELECT target_captain_id || ',' || target_vehicle_id || ',' || target_selection_revision || ',' || target_identity_revision FROM fulfillment.deliveries WHERE order_id=9961001;")
        check("Targeted offer snapshots selected vehicle and revisions", snap == f"99604,{v1_id},{sel1_rev},1", f"snap={snap}")
        check("Captain board exposes the targeted binding", sql(
            f"SELECT vehicle_binding->>'vehicleId' FROM fulfillment.captain_board WHERE provider_subject='{cap_a_sub}' AND order_id=9961001;"
        ) == str(v1_id))
        check("Unrelated Captain cannot see the targeted binding", sql(
            f"SELECT count(*) FROM fulfillment.captain_board WHERE provider_subject='{cap_b_sub}' AND order_id=9961001;"
        ) == "0")

        # 2. Unrelated Captain B cannot claim targeted offer.
        b_res = int(sql(f"SELECT fulfillment.transition_with_vehicle('{cap_b_sub}',9961001,{rev},'claim',NULL,{v1_id},{sel1_rev},1);"))
        check("Unrelated Captain B denied targeted offer", b_res == 0, f"b_res={b_res}")

        # 3. Captain A claiming with wrong vehicle binding fails with 40001.
        wrong_bind = sql_result(f"SELECT fulfillment.transition_with_vehicle('{cap_a_sub}',9961001,{rev},'claim',NULL,{v2_id},{sel1_rev},1);")
        check("Wrong vehicle binding rejected on targeted offer",
              wrong_bind.returncode != 0 and "targeted offer vehicle binding changed" in wrong_bind.stderr.lower(), wrong_bind.stderr)

        # 4. Captain A changes selection from V1 -> V2 -> existing targeted offer is stale!
        sel2_rev = int(sql(f"""
            SELECT (fulfillment.select_registered_vehicle('{cap_a_sub}','99630000-0000-4000-8000-000000000006',{v2_id},{sel1_rev})->>'revision')::bigint;
        """))
        stale_old = sql_result(f"SELECT fulfillment.transition_with_vehicle('{cap_a_sub}',9961001,{rev},'claim',NULL,{v1_id},{sel1_rev},1);")
        check("Stale old selection rejected after Captain changes vehicle",
              stale_old.returncode != 0 and "vehicle selection changed" in stale_old.stderr.lower(), stale_old.stderr)
        stale_new = sql_result(f"SELECT fulfillment.transition_with_vehicle('{cap_a_sub}',9961001,{rev},'claim',NULL,{v2_id},{sel2_rev},1);")
        check("New selection rejected against old targeted offer snapshot",
              stale_new.returncode != 0 and "targeted offer vehicle binding changed" in stale_new.stderr.lower(), stale_new.stderr)

        # The Merchant can immediately issue a fresh offer for the same Captain.
        old_rev = rev
        rev = int(sql(f"SELECT fulfillment.offer_to_bthwani_captain('{merch_sub}',{store_id},9961001,{rev},99604);"))
        check("Merchant replaces stale unclaimed targeted offer", rev > old_rev, f"rev={rev}")
        check("Replacement captures the new selection", sql(
            "SELECT target_vehicle_id || ',' || target_selection_revision || ',' || target_identity_revision "
            "FROM fulfillment.deliveries WHERE order_id=9961001;"
        ) == f"{v2_id},{sel2_rev},1")
        check("Old offer revision cannot claim replacement", int(sql(
            f"SELECT fulfillment.transition_with_vehicle('{cap_a_sub}',9961001,{old_rev},'claim',NULL,{v2_id},{sel2_rev},1);"
        )) == -1)
        check("Unrelated Merchant cannot replace targeted offer", int(sql(
            f"SELECT fulfillment.offer_to_bthwani_captain('{cust_sub}',{store_id},9961001,{rev},99604);"
        )) == 0)

        # 5. Expire offer and return to automatic distribution via request (clears target_* snapshot).
        old_rev = rev
        rev = int(sql(f"SELECT fulfillment.reoffer_automatic('{merch_sub}',{store_id},9961001,{rev});"))
        check("Merchant returns a pending targeted offer to automatic distribution", rev > old_rev, f"rev={rev}")
        cleared = sql("SELECT COALESCE(target_captain_id::text,'NULL') || ',' || COALESCE(target_vehicle_id::text,'NULL') || ',' || COALESCE(target_selection_revision::text,'NULL') || ',' || COALESCE(target_identity_revision::text,'NULL') FROM fulfillment.deliveries WHERE order_id=9961001;")
        check("Automatic distribution clears targeted vehicle snapshot", cleared == "NULL,NULL,NULL,NULL", f"cleared={cleared}")

        # 6. Captain A claims open offer with current binding (V2, sel2_rev, 1).
        rev = int(sql(f"SELECT fulfillment.transition_with_vehicle('{cap_a_sub}',9961001,{rev},'claim',NULL,{v2_id},{sel2_rev},1);"))
        check("Captain A claims open offer with current binding", rev > 3, f"rev={rev}")
        assigned = sql("SELECT stage || ',' || captain_id || ',' || (reservation_id IS NOT NULL)::text FROM fulfillment.deliveries WHERE order_id=9961001;")
        check("Claim creates atomic reservation on deliveries", assigned == "assigned,99604,true", f"assigned={assigned}")
        snapshot = sql(f"SELECT assigned_vehicle::text FROM commerce.customer_orders WHERE provider_subject='{cust_sub}' AND id=9961001;")
        check("Customer reads captured vehicle without internal identity", json.loads(snapshot) == {
            "vehicleType": "motorcycle", "plateNumber": "TO-202", "makeModel": "Bike", "color": "black",
        })
        check("Merchant reads the same captured vehicle", json.loads(sql(
            f"SELECT assigned_vehicle::text FROM commerce.store_orders WHERE provider_subject='{merch_sub}' AND id=9961001;"
        )) == json.loads(snapshot))
        check("Captain board reads the same captured vehicle", json.loads(sql(
            f"SELECT assigned_vehicle::text FROM fulfillment.captain_board WHERE provider_subject='{cap_a_sub}' AND order_id=9961001;"
        )) == json.loads(snapshot))
        check("Unrelated Customer cannot read the vehicle snapshot", sql(
            f"SELECT count(*) FROM commerce.customer_orders WHERE provider_subject='{cap_b_sub}' AND id=9961001;"
        ) == "0")
        vehicle_revision = int(sql(f"SELECT revision FROM fulfillment.registered_vehicles WHERE id={v2_id};"))
        sql(f"SELECT fulfillment.update_registered_vehicle('{cap_a_sub}','99630000-0000-4000-8000-000000000007',"
            f"{v2_id},{vehicle_revision},'motorcycle','TO-202','Bike','red');")
        check("Later preference edits preserve the captured vehicle", json.loads(sql(
            f"SELECT assigned_vehicle::text FROM commerce.customer_orders WHERE provider_subject='{cust_sub}' AND id=9961001;"
        )) == json.loads(snapshot))
        check("Identical claim replay is idempotent", int(sql(
            f"SELECT fulfillment.claim_with_vehicle('{cap_a_sub}',9961001,{rev-1},{v2_id},{sel2_rev},1);"
        )) == rev)
        check("Different binding cannot replay the claim", int(sql(
            f"SELECT fulfillment.claim_with_vehicle('{cap_a_sub}',9961001,{rev-1},{v1_id},{sel1_rev},1);"
        )) == -1)

        # 7. Merchant reoffers assigned order -> releases reservation with 'reoffered' and opens automatic offer.
        rev = int(sql(f"SELECT fulfillment.transition_with_vehicle('{merch_sub}',9961001,{rev},'reoffer',{store_id},NULL,NULL,NULL);"))
        check("Merchant reoffers assigned order", rev > 4, f"rev={rev}")
        check("Reoffered reservation released with reoffered outcome",
              sql(f"SELECT count(*) FROM fulfillment.vehicle_assignment_reservations WHERE kind='store' AND task_id=9961001 AND vehicle_id={v2_id} AND released_at IS NOT NULL AND release_outcome='reoffered';") == "1")

        # 8. Captain A re-claims open offer (new generation) and declines pre-custody.
        rev = int(sql(f"SELECT fulfillment.transition_with_vehicle('{cap_a_sub}',9961001,{rev},'claim',NULL,{v2_id},{sel2_rev},1);"))
        check("Captain A claims reoffered open offer", rev > 5, f"rev={rev}")
        rev = int(sql(f"SELECT fulfillment.transition_with_vehicle('{cap_a_sub}',9961001,{rev},'decline',NULL,NULL,NULL,NULL);"))
        check("Pre-custody decline succeeds", rev > 6, f"rev={rev}")
        check("Declined reservation released with declined outcome",
              sql(f"SELECT count(*) FROM fulfillment.vehicle_assignment_reservations WHERE kind='store' AND task_id=9961001 AND vehicle_id={v2_id} AND released_at IS NOT NULL AND release_outcome='declined';") == "1")

        elapsed = time.monotonic() - started
        print(f"RESULT {checks} targeted offer checks passed in {elapsed:.2f}s", flush=True)
    finally:
        sp.run(["docker", "rm", "-f", name], capture_output=True)
        for v in volumes:
            sp.run(["docker", "volume", "rm", v], capture_output=True)
        print("PASS owned targeted offer test container and volumes removed", flush=True)


if __name__ == "__main__":
    main()
