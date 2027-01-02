"""Verify passenger case eligibility against concurrent ride changes."""
from concurrent.futures import ThreadPoolExecutor
import json
import time

PASSENGER = "'00000000-0000-4000-8000-000000916002'"
REQUEST = "'00000000-0000-4000-8000-000000916022'"


def verify(execute, database):
    clone = "passenger_ride_case_race"
    execute(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        def sql(statement):
            return execute(statement, clone)

        ride = int(sql("SELECT id FROM mobility.rides WHERE request_id='00000000-0000-4000-8000-000000916003';"))
        sql("INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (916010); "
            "INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (916010,916010,'active'); "
            "INSERT INTO fulfillment.captains(person_id,active,availability_revision,service) VALUES (916010,true,1,'passenger');")

        def assign():
            return ("BEGIN; SET LOCAL session_replication_role=replica; "
                    f"UPDATE mobility.rides SET status='in_progress',captain_person_id=916010 WHERE id={ride}; COMMIT;")

        def wait(name, event, future):
            deadline = time.monotonic() + 10
            while sql(f"SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='{name}' AND {event});") != "t":
                if future.done():
                    future.result()
                    raise AssertionError(f"{name} finished before {event}")
                if time.monotonic() > deadline:
                    raise AssertionError(f"{name} did not reach {event}")
                time.sleep(.02)

        create = f"SELECT support.create_ride_case({PASSENGER},{ride},{REQUEST},'Safety help','Please help');"
        sql(assign())
        with ThreadPoolExecutor(max_workers=2) as pool:
            holder = pool.submit(sql, "SET application_name='ride-case-holder'; SET ROLE scope_runtime; BEGIN; "
                                 + create + " SELECT pg_sleep(1.5); COMMIT;")
            wait("ride-case-holder", "wait_event='PgSleep'", holder)
            change = pool.submit(sql, "SET application_name='ride-case-change'; BEGIN; "
                                 "SET LOCAL session_replication_role=replica; "
                                 f"UPDATE mobility.rides SET status='cancelled',captain_person_id=NULL WHERE id={ride}; COMMIT;")
            wait("ride-case-change", "wait_event_type='Lock'", change)
            holder.result()
            change.result()
        recovered = json.loads(sql(f"SET ROLE scope_runtime; SELECT support.ride_case_by_request({PASSENGER},{REQUEST});"))
        replay = json.loads(sql("SET ROLE scope_runtime; " + create))
        assert recovered == replay
        assert sql(f"SET ROLE scope_runtime; SELECT support.create_ride_case({PASSENGER},{ride},gen_random_uuid(),'Safety help','Please help');") == "404"
        # A lifecycle change that wins the lock must prevent a new case.
        sql(assign())
        with ThreadPoolExecutor(max_workers=2) as pool:
            holder = pool.submit(sql, "SET application_name='ride-change-holder'; BEGIN; "
                                 "SET LOCAL session_replication_role=replica; "
                                 f"UPDATE mobility.rides SET status='cancelled',captain_person_id=NULL WHERE id={ride}; "
                                 "SELECT pg_sleep(1.5); COMMIT;")
            wait("ride-change-holder", "wait_event='PgSleep'", holder)
            create_new = pool.submit(sql, "SET application_name='ride-case-new'; SET ROLE scope_runtime; "
                                     f"SELECT support.create_ride_case({PASSENGER},{ride},gen_random_uuid(),'Safety help','Please help');")
            wait("ride-case-new", "wait_event_type='Lock'", create_new)
            holder.result()
            assert create_new.result() == "404"
        print("PASS passenger ride case authorization, recovery and lifecycle serialization")
    finally:
        execute(f"DROP DATABASE {clone} WITH (FORCE);", database)
