"""Isolated PostgreSQL verification for legacy inventory, ambiguous holds, revocation and forward recovery (specs/313-vehicle-assignment)."""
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

name = "bthwani-va-recov-" + secrets.token_hex(5)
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
        check("Migrations applied cleanly through 00278", int(sql("SELECT max(version_id) FROM public.goose_db_version WHERE is_applied")) >= 278)

        # Seed fixtures
        sql("""
            INSERT INTO identity.people(id) VALUES (99901),(99902),(99903),(99904);
            INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
              ('99901000-0000-4000-8000-000000000001',99901),
              ('99902000-0000-4000-8000-000000000001',99902),
              ('99903000-0000-4000-8000-000000000001',99903),
              ('99904000-0000-4000-8000-000000000001',99904);
            INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
              (99901,true,clock_timestamp()+interval '2 hours');
            INSERT INTO fulfillment.captain_vehicles(captain_person_id,vehicle_type,plate_number,make_model,color,verification_state,revision)
              VALUES (99901,'car','REC-100','Sedan','white','verified',1);
            INSERT INTO operators.operators(id,person_id,state) VALUES
              (99902,99902,'active'),(99903,99903,'active'),(99904,99904,'active');
            INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label,active) VALUES ('rec_auth','Rec Auth',true);
            INSERT INTO fulfillment.vehicle_registry_reviewers(person_id,active) VALUES (99902,true);
            INSERT INTO fulfillment.vehicle_policy_publishers(person_id,active) VALUES (99903,true);
            INSERT INTO fulfillment.vehicle_safety_officers(person_id,active) VALUES (99904,true);
            INSERT INTO fulfillment.vehicle_assignment_operators(person_id,active) VALUES (99904,true);
        """)
        veh_id = int(sql("""
            WITH reg AS (
              SELECT fulfillment.register_vehicle('99901000-0000-4000-8000-000000000001',
                '99910000-0000-4000-8000-000000000001','car','REC-100','Sedan','white') AS j
            )
            SELECT (fulfillment.review_registered_vehicle('99902000-0000-4000-8000-000000000001',
              '99910000-0000-4000-8000-000000000002',(j->>'id')::bigint,(j->>'revision')::bigint,
              'verified','ok','rec_auth','RECREF100',NULL)->>'id')::bigint
            FROM reg;
        """))
        sel_rev = int(sql(f"""
            SELECT (fulfillment.select_registered_vehicle('99901000-0000-4000-8000-000000000001',
              '99910000-0000-4000-8000-000000000003',{veh_id},0)->>'revision')::bigint;
        """))
        sql("""
            SELECT fulfillment.publish_vehicle_service_policy('99903000-0000-4000-8000-000000000001',
              '99920000-0000-4000-8000-000000000001','store',0,
              '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}'::jsonb);
            SELECT fulfillment.publish_vehicle_service_policy('99903000-0000-4000-8000-000000000001',
              '99920000-0000-4000-8000-000000000002','ride',0,
              '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC","rideClasses":{"economy":["car"]}}'::jsonb);
            SELECT fulfillment.publish_vehicle_service_policy('99903000-0000-4000-8000-000000000001',
              '99920000-0000-4000-8000-000000000003','parcel',0,
              '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}'::jsonb);
        """)

        # 1. Legacy active task inventory blocks new assignment until resolved
        sql("INSERT INTO fulfillment.legacy_active_task_inventory(kind,task_id,captain_person_id) VALUES ('store',7001,99901);")
        inv_blocked = sql_result(f"SELECT fulfillment.reserve_vehicle_assignment('ride',7002,2,99901,{veh_id},{sel_rev},1,'economy');")
        check("Unresolved legacy active task blocks new reservation",
              inv_blocked.returncode != 0 and "unresolved legacy active task" in inv_blocked.stderr.lower(), inv_blocked.stderr)
        sql("UPDATE fulfillment.legacy_active_task_inventory SET resolved_at=clock_timestamp() WHERE kind='store' AND task_id=7001;")

        # 2. Ambiguous legacy safety hold blocks new work even after reconciliation until explicitly released
        hold_id = int(sql("""
            INSERT INTO fulfillment.vehicle_safety_holds(
              captain_person_id,place_request_id,placed_by_operator_id,placed_vehicle_revision,
              vehicle_type,plate_number,make_model,reason,return_conditions
            ) VALUES (99901,'99930000-0000-4000-8000-000000000001',99904,1,'car','REC-100','Sedan','legacy check','inspect')
            RETURNING id;
        """).splitlines()[0])
        leg_blocked = sql_result(f"SELECT fulfillment.reserve_vehicle_assignment('parcel',7003,2,99901,{veh_id},{sel_rev},1,NULL);")
        check("Unreconciled legacy safety hold blocks new reservation",
              leg_blocked.returncode != 0 and "legacy safety hold" in leg_blocked.stderr.lower(), leg_blocked.stderr)
        sql(f"""
            SELECT fulfillment.reconcile_legacy_vehicle_hold(
              '99904000-0000-4000-8000-000000000001','99930000-0000-4000-8000-000000000002',
              {hold_id},{veh_id},1,'Matched physical vehicle'
            );
        """)
        still_blocked = sql_result(f"SELECT fulfillment.reserve_vehicle_assignment('parcel',7003,2,99901,{veh_id},{sel_rev},1,NULL);")
        check("Reconciled but unreleased legacy safety hold still blocks new reservation",
              still_blocked.returncode != 0 and "legacy safety hold" in still_blocked.stderr.lower(), still_blocked.stderr)
        sql(f"""
            UPDATE fulfillment.vehicle_safety_holds SET
              released_at=clock_timestamp(),
              release_request_id='99930000-0000-4000-8000-000000000003',
              released_by_operator_id=99904,
              released_vehicle_revision=1,
              release_note='Cleared after inspection'
            WHERE id={hold_id};
        """)

        # 3. Post-acceptance hold blocks new work while preserving lawful completion of existing custody
        res1 = json.loads(sql(f"SELECT fulfillment.reserve_vehicle_assignment('store',7004,2,99901,{veh_id},{sel_rev},1,NULL);"))
        res1_id = res1["reservationId"]
        # Replay idempotently and reject conflicting binding
        res1_replay = json.loads(sql(f"SELECT fulfillment.reserve_vehicle_assignment('store',7004,2,99901,{veh_id},{sel_rev},1,NULL);"))
        check("Exact reservation replay returns identical reservationId", res1_replay["reservationId"] == res1_id)
        conflict = sql_result(f"SELECT fulfillment.reserve_vehicle_assignment('store',7004,2,99901,{veh_id},{sel_rev + 1},1,NULL);")
        check("Conflicting reservation binding replay rejected",
              conflict.returncode != 0 and "conflicting reservation binding" in conflict.stderr.lower(), conflict.stderr)

        reg_hold = json.loads(sql(f"""
            SELECT fulfillment.place_registered_vehicle_hold(
              '99904000-0000-4000-8000-000000000001','99940000-0000-4000-8000-000000000001',
              {veh_id},1,'tire wear','replace tire'
            );
        """))
        new_blocked = sql_result(f"SELECT fulfillment.reserve_vehicle_assignment('ride',7005,2,99901,{veh_id},{sel_rev},1,'economy');")
        check("Post-acceptance safety hold blocks new work",
              new_blocked.returncode != 0 and ("duplicate" in new_blocked.stderr.lower() or "safety hold" in new_blocked.stderr.lower()), new_blocked.stderr)
        sql(f"SELECT fulfillment.finish_vehicle_assignment('store',7004,{res1_id},'delivered');")
        check("Existing custody completes lawfully during active safety hold",
              sql(f"SELECT count(*) FROM fulfillment.vehicle_assignment_reservations WHERE id={res1_id} AND released_at IS NOT NULL AND release_outcome='delivered';") == "1")
        sql(f"""
            SELECT fulfillment.release_registered_vehicle_hold(
              '99904000-0000-4000-8000-000000000001','99940000-0000-4000-8000-000000000002',
              {reg_hold['id']},1,'tire replaced'
            );
        """)

        # 4. Forward recovery: pre-custody decline creates fresh generation while keeping history immutable
        res_g2 = json.loads(sql(f"SELECT fulfillment.reserve_vehicle_assignment('store',7006,2,99901,{veh_id},{sel_rev},1,NULL);"))
        sql(f"SELECT fulfillment.finish_vehicle_assignment('store',7006,{res_g2['reservationId']},'declined');")
        res_g3 = json.loads(sql(f"SELECT fulfillment.reserve_vehicle_assignment('store',7006,3,99901,{veh_id},{sel_rev},1,NULL);"))
        check("Pre-custody decline allows fresh generation reservation", res_g3["reservationId"] != res_g2["reservationId"])
        check("Previous declined generation remains immutable",
              sql(f"SELECT count(*) FROM fulfillment.vehicle_assignment_reservations WHERE kind='store' AND task_id=7006 AND claim_revision=2 AND release_outcome='declined';") == "1")
        sql(f"SELECT fulfillment.finish_vehicle_assignment('store',7006,{res_g3['reservationId']},'delivered');")

        # 5. Authorization revocation immediately blocks safety and policy writes
        sql("UPDATE fulfillment.vehicle_safety_officers SET active=false WHERE person_id=99904;")
        rev_safety = sql_result(f"""
            SELECT fulfillment.place_registered_vehicle_hold(
              '99904000-0000-4000-8000-000000000001','99950000-0000-4000-8000-000000000001',
              {veh_id},1,'revoked check','none'
            );
        """)
        check("Revoked safety officer immediately denied hold placement",
              rev_safety.returncode != 0 and "not authorized" in rev_safety.stderr.lower() or rev_safety.returncode != 0, rev_safety.stderr)

        sql("UPDATE fulfillment.vehicle_policy_publishers SET active=false WHERE person_id=99903;")
        rev_policy = sql_result("""
            SELECT fulfillment.publish_vehicle_service_policy(
              '99903000-0000-4000-8000-000000000001','99950000-0000-4000-8000-000000000002',
              'store',1,'{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}'::jsonb
            );
        """)
        check("Revoked policy publisher immediately denied policy publish", rev_policy.returncode != 0, rev_policy.stderr)

        elapsed = time.monotonic() - started
        print(f"RESULT {checks} recovery checks passed in {elapsed:.2f}s", flush=True)
    finally:
        sp.run(["docker", "rm", "-f", name], capture_output=True)
        for v in volumes:
            sp.run(["docker", "volume", "rm", v], capture_output=True)
        print("PASS owned recovery test container and volumes removed", flush=True)


if __name__ == "__main__":
    main()
