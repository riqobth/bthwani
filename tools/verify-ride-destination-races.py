"""Exercise destination decisions against competing writes in an isolated database."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from uuid import uuid4
import json
import time


def verify(execute, database):
    clone = "ride_destination_" + uuid4().hex
    execute(f"CREATE DATABASE {clone} TEMPLATE {database};", database)

    def sql(statement):
        return execute(statement, clone)

    passenger = "'00000000-0000-4000-8000-000000937002'"
    captain = "'00000000-0000-4000-8000-000000937003'"
    try:
        sql("""
          INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (937001),(937002),(937003);
          INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
           ('00000000-0000-4000-8000-000000937002',937002),('00000000-0000-4000-8000-000000937003',937003);
          INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (937003,937003,'active');
          INSERT INTO fulfillment.captains(person_id,active,availability_revision,service) VALUES (937003,true,1,'passenger');
          UPDATE fulfillment.captains SET service='passenger' WHERE person_id=937003;
          INSERT INTO geography.cities(id,country_code,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
           VALUES (937010,'YE','Destination race',true,1,937001);
          INSERT INTO geography.service_areas(id,city_id,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
           VALUES (937011,937010,'Area',true,1,937001);
        """)

        def prepare():
            request, change = str(uuid4()), str(uuid4())
            ride = json.loads(sql(f"SELECT mobility.request_ride({passenger},937011,'A',937011,'B','economy',"
                                  f"'{request}',NULL,15,44,NULL,15.01,44.01,NULL,NULL,NULL,NULL,NULL);"))["id"]
            sql(f"SET session_replication_role=replica; UPDATE mobility.rides SET status='in_progress',"
                f"captain_person_id=937003,fare_minor=90000,fare_currency='YER',fare_approved_revision=revision "
                f"WHERE id={ride}; SET session_replication_role=origin;")
            sql(f"INSERT INTO mobility.ride_fare_offers(ride_id,captain_id,amount_minor,ceiling_minor,currency,expires_at,selected_at) "
                f"VALUES({ride},937003,90000,100000,'YER',clock_timestamp()+interval '2 minutes',clock_timestamp());")
            revision = int(sql(f"SELECT revision FROM mobility.rides WHERE id={ride};"))
            result = json.loads(sql(f"SELECT mobility.change_ride_destination({passenger},{ride},'{change}',"
                                    f"'request',NULL,{revision},937011,'C',NULL,15.02,44.02,NULL);"))
            assert result["state"] == "requested"
            result = json.loads(sql(f"SELECT mobility.change_ride_destination({captain},{ride},'{change}',"
                                    f"'propose','{change}',{revision},NULL,NULL,NULL,NULL,NULL,95000);"))
            assert result["state"] == "proposed"
            return ride, change, revision

        ride, change, revision = prepare()
        barrier = Barrier(2)

        def decide(action):
            barrier.wait(timeout=15)
            return json.loads(sql(f"SET ROLE scope_runtime; SELECT mobility.change_ride_destination({passenger},"
                                  f"{ride},'{change}','{action}','{change}',{revision},NULL,NULL,NULL,NULL,NULL,NULL);"))

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(decide, ["accept", "decline"]))
        winners = [r for r in results if isinstance(r, dict)]
        assert len(winners) == 1 and 409 in results, results
        state = winners[0]["state"]
        actual = json.loads(sql(f"SELECT json_build_array(dropoff_address,fare_minor,revision) FROM mobility.rides WHERE id={ride};"))
        assert actual == (["C", 95000, revision + 1] if state == "accepted" else ["B", 90000, revision]), actual

        ride, change, revision = prepare()
        barrier = Barrier(2)

        def accept():
            barrier.wait(timeout=15)
            return json.loads(sql(f"SET ROLE scope_runtime; SELECT mobility.change_ride_destination({passenger},"
                                  f"{ride},'{change}','accept','{change}',{revision},NULL,NULL,NULL,NULL,NULL,NULL);"))

        def complete():
            barrier.wait(timeout=15)
            return int(sql(f"WITH changed AS (UPDATE mobility.rides SET status='completed',revision=revision+1 "
                           f"WHERE id={ride} AND revision={revision} AND status='in_progress' RETURNING id) "
                           "SELECT count(*) FROM changed;"))

        with ThreadPoolExecutor(max_workers=2) as pool:
            a, b = pool.submit(accept), pool.submit(complete)
            decision, completed = a.result(), b.result()
        assert (isinstance(decision, dict) and decision["state"] == "accepted" and completed == 0) or (
            decision == 409 and completed == 1), (decision, completed)
        # Hold the admission row while a payer attempts to accept. Revocation must win.
        ride, change, revision = prepare()
        with ThreadPoolExecutor(max_workers=2) as pool:
            revoke = pool.submit(sql, "BEGIN; UPDATE fulfillment.captains SET active=false WHERE person_id=937003; "
                               "SELECT pg_sleep(15) /* destination_revocation */; COMMIT;")
            deadline = time.monotonic() + 10
            while sql("SELECT count(*) FROM pg_stat_activity WHERE wait_event='PgSleep' "
                      "AND query LIKE '%destination_revocation%' AND pid<>pg_backend_pid();") != "1":
                if time.monotonic() >= deadline:
                    raise AssertionError("Revocation did not acquire the admission lock")
                time.sleep(0.05)
            accept_wait = pool.submit(sql, f"SET ROLE scope_runtime; SELECT mobility.change_ride_destination({passenger},"
                                      f"{ride},'{change}','accept','{change}',{revision},NULL,NULL,NULL,NULL,NULL,NULL) "
                                      "/* destination_acceptance_wait */;")
            while sql("SELECT count(*) FROM pg_stat_activity WHERE wait_event_type='Lock' "
                      "AND query LIKE '%destination_acceptance_wait%' AND pid<>pg_backend_pid();") != "1":
                if revoke.done() or accept_wait.done() or time.monotonic() >= deadline:
                    raise AssertionError("Acceptance did not wait on the admission lock")
                time.sleep(0.05)
            revoke.result()
            decision = json.loads(accept_wait.result())
        assert decision == 409, decision
        assert sql(f"SELECT dropoff_address FROM mobility.rides WHERE id={ride};") == "B"
        sql("UPDATE fulfillment.captains SET active=true WHERE person_id=937003;")
        print("PASS destination decision, completion and admission concurrency")
    finally:
        execute(f"DROP DATABASE {clone} WITH (FORCE);", database)
