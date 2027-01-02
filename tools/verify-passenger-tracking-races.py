"""Verify ride tracking against concurrent revocation and route changes."""
from concurrent.futures import ThreadPoolExecutor
import json
import time
from uuid import uuid4

OWNER = "'00000000-0000-4000-8000-000000916002'"


def verify(execute, database):
    run_id = uuid4().hex
    clone = "passenger_tracking_" + run_id
    execute(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        def sql(statement):
            return execute(statement, clone)

        sql("INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (930010); "
            "INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (930010,930010,'active'); "
            "INSERT INTO fulfillment.captains(person_id,active,availability_revision,service) VALUES (930010,true,1,'passenger'); "
            "SET session_replication_role=replica; UPDATE mobility.rides SET status='in_progress',captain_person_id=930010 "
            "WHERE request_id='00000000-0000-4000-8000-000000916003'; SET session_replication_role=origin;")
        ride, revision, pickup, dropoff, intermediate = json.loads(sql(
            "SELECT json_build_array(id,revision,pickup_address,dropoff_address,intermediate_address) FROM mobility.rides "
            "WHERE request_id='00000000-0000-4000-8000-000000916003';"))

        def literal(value):
            return "NULL" if value is None else "'" + value.replace("'", "''") + "'"

        def create(version, token):
            return (f"SELECT mobility.change_ride_tracking_route({OWNER},{ride},{version},repeat('{token}',64),"
                    f"{revision},{literal(pickup)},{literal(dropoff)},{literal(intermediate)});")

        def wait(name, event, future):
            name += "-" + run_id
            deadline = time.monotonic() + 10
            while sql(f"SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='{name}' AND {event});") != "t":
                if future.done():
                    future.result()
                    raise AssertionError(f"{name} finished before {event}")
                if time.monotonic() > deadline:
                    raise AssertionError(f"{name} did not reach {event}")
                time.sleep(.02)

        initial = json.loads(sql("SET ROLE scope_runtime; " + create(0, "a")))
        assert initial["active"]
        with ThreadPoolExecutor(max_workers=2) as pool:
            reader = pool.submit(sql, f"SET application_name='ride-tracking-reader-{run_id}'; SET ROLE scope_runtime; "
                "BEGIN; SELECT mobility.public_ride_tracking(repeat('a',64)); SELECT pg_sleep(1.5); COMMIT;")
            wait("ride-tracking-reader", "wait_event='PgSleep'", reader)
            revoke = pool.submit(sql, f"SET application_name='ride-tracking-revoke-{run_id}'; SET ROLE scope_runtime; "
                f"SELECT mobility.change_ride_tracking_route({OWNER},{ride},1,NULL,NULL,NULL,NULL,NULL);")
            wait("ride-tracking-revoke", "wait_event_type='Lock'", revoke)
            reader.result()
            assert json.loads(revoke.result())["active"] is False
        assert sql("SET ROLE scope_runtime; SELECT mobility.public_ride_tracking(repeat('a',64));") == "404"
        with ThreadPoolExecutor(max_workers=2) as pool:
            route = pool.submit(sql, f"SET application_name='ride-route-holder-{run_id}'; BEGIN; "
                f"UPDATE mobility.rides SET status='cancelled',revision=revision+1 WHERE id={ride}; "
                "SELECT pg_sleep(1.5); COMMIT;")
            wait("ride-route-holder", "wait_event='PgSleep'", route)
            create_old = pool.submit(sql, f"SET application_name='ride-old-consent-{run_id}'; SET ROLE scope_runtime; " + create(2, "b"))
            wait("ride-old-consent", "wait_event_type='Lock'", create_old)
            route.result()
            assert create_old.result() == "409"
        print("PASS passenger tracking concurrent revocation and stale consent")
    finally:
        execute(f"DROP DATABASE {clone} WITH (FORCE);", database)
