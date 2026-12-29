"""Verify Store suspension behavior and serialized checkout on an isolated database."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]
OP = "'00000000-0000-4000-8000-000000929003'"
CUSTOMER = "'00000000-0000-4000-8000-000000929001'"


def verify(execute, database):
    clone = "store_suspension_race"
    execute(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        query = lambda statement: execute(statement, clone)
        base = ROOT / "backend/internal/modules/merchants/testdata"
        query((base / "store_suspension_fixture.sql").read_text())
        query((base / "store_suspension_verify.sql").read_text())
        query((base / "store_intake_readiness_verify.sql").read_text())

        def sql_query(statement):
            return query(statement)

        sql = sql_query

        def key(n):
            return f"'00000000-0000-4000-8000-000000{n}'"


        def checkout(n):
            return (f"SELECT commerce.create_order_with_tender({CUSTOMER},929002,{key(n)},"
                    "ARRAY[929002::bigint],ARRAY[1],'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);")


        def change(n, rev, state):
            return f"SELECT merchants.set_store_suspension({OP},929002,{key(n)},{rev},'{state}','Synthetic review');"


        def wait_for(condition, future, message):
            until = time.monotonic() + 10
            while sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE " + condition + ");") != "t":
                if future.done():
                    future.result()
                    raise AssertionError(message)
                if time.monotonic() >= until:
                    raise AssertionError(message)
                time.sleep(0.02)


        def sleeping(name, future):
            wait_for(f"application_name='{name}' AND wait_event='PgSleep'", future, "Holder did not reach barrier")


        def blocked(name, future):
            wait_for(f"application_name='{name}' AND wait_event_type='Lock'", future, "Contender did not block")


        def named(name, command):
            return sql(f"SET application_name='{name}'; SET ROLE scope_runtime; " + command)


        def hold(name, command):
            return named(name, "BEGIN; " + command + " SELECT pg_sleep(1.5); COMMIT;")


        def run_races():
            with ThreadPoolExecutor(max_workers=4) as pool:
                profile = int(sql("SELECT revision FROM merchants.store_drafts WHERE store_id=929002;"))
                owner = "'00000000-0000-4000-8000-000000929002'"

                def location(revision, point):
                    coordinates = "NULL,NULL" if point is None else point
                    return (f"SELECT merchants.set_store_discovery_location({owner},929002,{revision},"
                            f"{profile},{coordinates});")

                def review(revision, approve, reason):
                    return (f"SELECT merchants.review_store_discovery_location({OP},929002,{revision},"
                            f"{str(approve).lower()},'{reason}');")

                assert named("location-initial", location(0, "15.3,44.2")) == "1"
                assert named("location-pending", location(1, "15.4,44.3")) == "2"
                withdrawal = pool.submit(hold, "location-withdrawal", location(2, None))
                sleeping("location-withdrawal", withdrawal)
                stale = pool.submit(named, "location-stale-review", review(2, True, "Stale"))
                blocked("location-stale-review", stale)
                assert withdrawal.result() == "3" and stale.result() == "-1"
                assert named("location-reentry", location(3, "15.5,44.4")) == "4"
                approval = pool.submit(hold, "location-approval", review(4, True, "Verified"))
                sleeping("location-approval", approval)
                competing = pool.submit(named, "location-competing", review(4, False, "Rejected"))
                replay = pool.submit(named, "location-replay", review(4, True, "Verified"))
                blocked("location-competing", competing)
                blocked("location-replay", replay)
                assert approval.result() == "5" and competing.result() == "-1" and replay.result() == "5"
                assert sql("SELECT count(*) FROM merchants.store_discovery_location_reviews WHERE store_id=929002;") == "1"

                # A checkout committed before suspension retains its original order.
                first = pool.submit(hold, "suspension-checkout-holder", checkout(929111))
                sleeping("suspension-checkout-holder", first)
                suspended = pool.submit(named, "suspension-writer", change(929112, 0, "suspended"))
                blocked("suspension-writer", suspended)
                order = int(first.result())
                assert order > 0 and json.loads(suspended.result())["revision"] == "1"
                assert named("suspension-replay", checkout(929111)) == str(order)
                assert named("suspension-reject", checkout(929113)) == "-6"

                # Reactivation and a concurrent checkout serialize at the same gate.
                active = pool.submit(hold, "suspension-active-holder", change(929114, 1, "active"))
                sleeping("suspension-active-holder", active)
                during = pool.submit(named, "suspension-active-checkout", checkout(929115))
                blocked("suspension-active-checkout", during)
                assert json.loads(active.result())["revision"] == "2"
                assert int(during.result()) > 0

                # A suspension already in flight blocks and rejects a later checkout.
                suspension = pool.submit(hold, "suspension-holder", change(929116, 2, "suspended"))
                sleeping("suspension-holder", suspension)
                during = pool.submit(named, "suspension-blocked-checkout", checkout(929117))
                competing = pool.submit(named, "suspension-competing", change(929118, 2, "active"))
                replay = pool.submit(named, "suspension-command-replay", change(929116, 2, "suspended"))
                blocked("suspension-blocked-checkout", during)
                blocked("suspension-competing", competing)
                blocked("suspension-command-replay", replay)
                receipt = json.loads(suspension.result())
                assert receipt["revision"] == "3"
                assert during.result() == "-6" and competing.result() == "409"
                assert json.loads(replay.result()) == receipt
                assert sql("SELECT count(*) FROM merchants.store_suspension_decisions WHERE store_id=929002;") == "3"

                # Operator deactivation wins over a later command.
                deactivation = pool.submit(sql, "SET application_name='suspension-deactivate'; BEGIN; "
                                           "UPDATE operators.operators SET state='suspended' WHERE id=929003; "
                                           "SELECT pg_sleep(1.5); COMMIT;")
                sleeping("suspension-deactivate", deactivation)
                denied = pool.submit(named, "suspension-deactivated-writer", change(929119, 3, "active"))
                blocked("suspension-deactivated-writer", denied)
                deactivation.result()
                assert denied.result() == "404"



        run_races()
    finally:
        execute(f"DROP DATABASE {clone};", database)
