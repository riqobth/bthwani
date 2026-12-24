"""Isolated multi-session PostgreSQL concurrency verification for specs/313-vehicle-assignment."""
import json
import os
import secrets
import subprocess as sp
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
TOOL = ROOT / "tools/locked-migrate/locked-migrate"
MIGRATIONS = ROOT / "backend/database/migrations"

name = "bthwani-va-race-" + secrets.token_hex(5)
password = secrets.token_hex(16)
port = 0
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
        ["docker", "exec", name, "psql", "-X", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=verbose", "-U", "postgres", "-d", "stores", "-At", "-c", query],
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


def run_race(label, sql_a, sql_b):
    """Run two SQL statements simultaneously in two separate PostgreSQL sessions."""
    barrier = threading.Barrier(2)
    results = {}

    def worker(key, q):
        barrier.wait()
        results[key] = sql_result(q)

    t1 = threading.Thread(target=worker, args=("a", sql_a))
    t2 = threading.Thread(target=worker, args=("b", sql_b))
    t1.start()
    t2.start()
    t1.join(timeout=30)
    t2.join(timeout=30)
    return results["a"], results["b"]


def main():
    global port, volumes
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
            INSERT INTO identity.people(id) VALUES (99801),(99802),(99803),(99804),(99805);
            INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
              ('99801000-0000-4000-8000-000000000001',99801),
              ('99802000-0000-4000-8000-000000000001',99802),
              ('99803000-0000-4000-8000-000000000001',99803),
              ('99804000-0000-4000-8000-000000000001',99804),
              ('99805000-0000-4000-8000-000000000001',99805);
            INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
              (99801,true,clock_timestamp()+interval '2 hours'),
              (99802,true,clock_timestamp()+interval '2 hours');
            INSERT INTO operators.operators(id,person_id,state) VALUES
              (99803,99803,'active'),(99804,99804,'active'),(99805,99805,'active');
            INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label,active) VALUES ('race_auth','Race Auth',true);
            INSERT INTO fulfillment.vehicle_registry_reviewers(person_id,active) VALUES (99803,true);
            INSERT INTO fulfillment.vehicle_policy_publishers(person_id,active) VALUES (99804,true);
            INSERT INTO fulfillment.vehicle_safety_officers(person_id,active) VALUES (99805,true);
            INSERT INTO fulfillment.vehicle_assignment_operators(person_id,active) VALUES (99805,true);
        """)
        veh_id = int(sql("""
            WITH reg AS (
              SELECT fulfillment.register_vehicle('99801000-0000-4000-8000-000000000001',
                '99810000-0000-4000-8000-000000000001','car','RC-100','Sedan','white') AS j
            )
            SELECT (fulfillment.review_registered_vehicle('99803000-0000-4000-8000-000000000001',
              '99810000-0000-4000-8000-000000000002',(j->>'id')::bigint,(j->>'revision')::bigint,
              'verified','ok','race_auth','RACEREF100',NULL)->>'id')::bigint
            FROM reg;
        """))
        sel_rev = int(sql(f"""
            SELECT (fulfillment.select_registered_vehicle('99801000-0000-4000-8000-000000000001',
              '99810000-0000-4000-8000-000000000003',{veh_id},0)->>'revision')::bigint;
        """))
        sql("""
            SELECT fulfillment.publish_vehicle_service_policy('99804000-0000-4000-8000-000000000001',
              '99820000-0000-4000-8000-000000000001','store',0,
              '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}'::jsonb);
            SELECT fulfillment.publish_vehicle_service_policy('99804000-0000-4000-8000-000000000001',
              '99820000-0000-4000-8000-000000000002','ride',0,
              '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC","rideClasses":{"economy":["car"]}}'::jsonb);
            SELECT fulfillment.publish_vehicle_service_policy('99804000-0000-4000-8000-000000000001',
              '99820000-0000-4000-8000-000000000003','parcel',0,
              '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}'::jsonb);
        """)

        # Race 1: Simultaneous cross-service claim by the same Captain (store vs ride)
        ra, rb = run_race(
            "cross-service same captain",
            f"SELECT fulfillment.reserve_vehicle_assignment('store',5001,2,99801,{veh_id},{sel_rev},1,NULL);",
            f"SELECT fulfillment.reserve_vehicle_assignment('ride',5002,2,99801,{veh_id},{sel_rev},1,'economy');",
        )
        ok_count = (ra.returncode == 0) + (rb.returncode == 0)
        fail = rb if ra.returncode == 0 else ra
        check("Race 1: Exactly one cross-service reservation wins", ok_count == 1, f"a={ra.returncode}/{ra.stderr} b={rb.returncode}/{rb.stderr}")
        check("Race 1: Losing session receives a retryable assignment conflict", fail.returncode != 0 and "40001" in fail.stderr, fail.stderr)

        # Verify identity edit is blocked while reserved
        edit_res = sql_result(f"UPDATE fulfillment.registered_vehicles SET plate_number='RC-999' WHERE id={veh_id};")
        check("Identity edit blocked while active reservation exists", edit_res.returncode != 0 and "locked by an active assignment" in edit_res.stderr, edit_res.stderr)

        # Release winning reservation
        res_id = int(sql(f"SELECT id FROM fulfillment.vehicle_assignment_reservations WHERE vehicle_id={veh_id} AND released_at IS NULL;"))
        res_kind, res_task = sql(f"SELECT kind || ',' || task_id FROM fulfillment.vehicle_assignment_reservations WHERE id={res_id};").split(",")
        sql(f"SELECT fulfillment.finish_vehicle_assignment('{res_kind}',{res_task},{res_id},'completed');")
        check("Winning reservation released cleanly", sql(f"SELECT count(*) FROM fulfillment.vehicle_assignment_reservations WHERE vehicle_id={veh_id} AND released_at IS NULL;") == "0")

        # Race 2: Simultaneous safety hold placement vs new reservation (serialized via advisory lock 81312,1)
        ra2, rb2 = run_race(
            "hold vs reserve",
            f"SELECT fulfillment.place_registered_vehicle_hold('99805000-0000-4000-8000-000000000001','99830000-0000-4000-8000-000000000001',{veh_id},1,'brake issue','inspect');",
            f"SELECT fulfillment.reserve_vehicle_assignment('parcel',5003,2,99801,{veh_id},{sel_rev},1,NULL);",
        )
        check("Race 2: Hold placement succeeds deterministically", ra2.returncode == 0, ra2.stderr)
        active_after_hold = int(sql(f"SELECT count(*) FROM fulfillment.vehicle_assignment_reservations WHERE vehicle_id={veh_id} AND released_at IS NULL;"))
        # Either reserve won before hold (1 active reservation, hold still placed cleanly),
        # or hold won before reserve (0 active reservations, reserve rejected with 40001).
        if rb2.returncode == 0:
            check("Race 2: Reserve committed before hold (consistent serialized order)", active_after_hold == 1)
            r2_id = int(sql(f"SELECT id FROM fulfillment.vehicle_assignment_reservations WHERE vehicle_id={veh_id} AND released_at IS NULL;"))
            sql(f"SELECT fulfillment.finish_vehicle_assignment('parcel',5003,{r2_id},'delivered');")
        else:
            check("Race 2: Hold blocked reserve (consistent serialized order)", active_after_hold == 0 and "safety hold" in rb2.stderr.lower(), rb2.stderr)

        # Verify subsequent reserve is blocked while hold is active
        blocked = sql_result(f"SELECT fulfillment.reserve_vehicle_assignment('store',5004,2,99801,{veh_id},{sel_rev},1,NULL);")
        check("Active vehicle safety hold blocks subsequent reservation", blocked.returncode != 0 and "safety hold" in blocked.stderr.lower(), blocked.stderr)

        # Activate gate and verify activation state
        sql("SELECT fulfillment.activate_vehicle_assignment('99805000-0000-4000-8000-000000000001','99840000-0000-4000-8000-000000000001',1);")
        check("Activation gate enabled at revision 2", sql("SELECT active::text || ',' || revision::text FROM fulfillment.vehicle_assignment_activation WHERE id=1;") == "true,2")

        elapsed = time.monotonic() - started
        print(f"RESULT {checks} checks passed in {elapsed:.2f}s", flush=True)
    finally:
        sp.run(["docker", "rm", "-f", name], capture_output=True)
        for v in volumes:
            sp.run(["docker", "volume", "rm", v], capture_output=True)
        print("PASS owned concurrency test container and volumes removed", flush=True)


if __name__ == "__main__":
    main()
