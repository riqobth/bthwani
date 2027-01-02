"""Verify Captain safety case retries and ride lifecycle serialization."""
from concurrent.futures import ThreadPoolExecutor
import json
import time

CAPTAIN = "'00000000-0000-4000-8000-000000916010'"
KEY = "'00000000-0000-4000-8000-000000916020'"


def verify(execute, database):
    clone = "captain_ride_safety_race"
    execute(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        def sql(statement):
            return execute(statement, clone)

        ride = int(sql("SELECT id FROM mobility.rides WHERE request_id='00000000-0000-4000-8000-000000916003';"))
        sql("INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (916010); "
            f"INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ({CAPTAIN},916010); "
            "INSERT INTO fulfillment.captains(person_id,active,availability_revision,service) VALUES (916010,true,1,'passenger');")

        def state(status, captain):
            return ("BEGIN; SET LOCAL session_replication_role=replica; "
                    f"UPDATE mobility.rides SET status='{status}',captain_person_id={captain} WHERE id={ride}; COMMIT;")

        def create(body="'Help'", key=KEY):
            return f"SELECT support.create_captain_ride_case({CAPTAIN},{ride},{key},'Safety',{body});"

        def wait(name, event, future):
            deadline = time.monotonic() + 10
            while sql(f"SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='{name}' AND {event});") != "t":
                if future.done():
                    future.result()
                    raise AssertionError(f"{name} finished before {event}")
                if time.monotonic() > deadline:
                    raise AssertionError(f"{name} did not reach {event}")
                time.sleep(.02)

        sql("CREATE TABLE public.captain_safety_test_gate(id integer PRIMARY KEY);")

        def gate(number):
            return (f"DO $gate$ BEGIN WHILE NOT EXISTS(SELECT FROM public.captain_safety_test_gate WHERE id={number}) LOOP "
                    "IF clock_timestamp()>statement_timestamp()+interval '30 seconds' THEN RAISE EXCEPTION 'Gate timeout'; END IF; "
                    "PERFORM pg_sleep(0.02); END LOOP; END $gate$;")

        sql(state("in_progress", "916010"))
        with ThreadPoolExecutor(max_workers=2) as pool:
            first = pool.submit(sql, "SET application_name='captain-case-holder'; SET ROLE scope_runtime; BEGIN; "
                                + create() + " RESET ROLE; " + gate(1) + " COMMIT;")
            wait("captain-case-holder", "wait_event='PgSleep'", first)
            retry = pool.submit(sql, "SET application_name='captain-case-retry'; SET ROLE scope_runtime; " + create())
            wait("captain-case-retry", "wait_event_type='Lock'", retry)
            sql("INSERT INTO public.captain_safety_test_gate VALUES (1);")
            first.result()
            result = json.loads(retry.result())
        assert result["reporterRole"] == "captain"
        assert sql("SELECT count(*) FROM support.cases WHERE captain_person_id=916010;") == "1"
        assert sql("SET ROLE scope_runtime; " + create("'Changed'")) == "409"
        with ThreadPoolExecutor(max_workers=2) as pool:
            ending = pool.submit(sql, "SET application_name='captain-ride-end'; BEGIN; SET LOCAL session_replication_role=replica; "
                                 f"UPDATE mobility.rides SET status='cancelled',captain_person_id=NULL WHERE id={ride}; "
                                 + gate(2) + " COMMIT;")
            wait("captain-ride-end", "wait_event='PgSleep'", ending)
            late = pool.submit(sql, "SET application_name='captain-case-late'; SET ROLE scope_runtime; "
                               + create(key="gen_random_uuid()"))
            wait("captain-case-late", "wait_event_type='Lock'", late)
            sql("INSERT INTO public.captain_safety_test_gate VALUES (2);")
            ending.result()
            assert late.result() == "404"
        recovered = json.loads(sql(f"SET ROLE scope_runtime; SELECT support.captain_ride_case_by_request({CAPTAIN},{KEY});"))
        assert recovered == result
        print("PASS Captain safety authorization, concurrent replay and ride lifecycle serialization")
    finally:
        execute(f"DROP DATABASE {clone} WITH (FORCE);", database)
