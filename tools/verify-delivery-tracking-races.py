"""Verify tracking link serialization on a disposable database clone."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]
CUSTOMER = "'00000000-0000-4000-8000-000000929001'"


def verify(execute, database):
    clone = "delivery_tracking_race"
    execute(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        def sql(statement):
            return execute(statement, clone)

        sql((ROOT / "backend/internal/modules/merchants/testdata/store_suspension_fixture.sql").read_text())
        target = int(sql(f"SELECT commerce.create_order_with_tender({CUSTOMER},929002,"
                         "'00000000-0000-4000-8000-000000949001',ARRAY[929002::bigint],ARRAY[1],"
                         "'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);"))
        assert target > 0
        sql(f"""BEGIN; SET LOCAL session_replication_role=replica;
          UPDATE commerce.orders SET status='ready' WHERE id={target};
          INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES({target},929004,'authorized');
          COMMIT;""")

        def named(name, statement):
            return sql(f"SET application_name='{name}'; SET ROLE scope_runtime; " + statement)

        def change(version, token):
            value = "NULL" if token is None else f"'{token * 64}'"
            return f"SELECT commerce.change_delivery_tracking({CUSTOMER},{target},{version},{value});"

        def wait_for(name, event, future):
            deadline = time.monotonic() + 10
            while sql(f"SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='{name}' AND {event});") != "t":
                if future.done():
                    future.result()
                    raise AssertionError(f"{name} did not reach {event}")
                if time.monotonic() > deadline:
                    raise AssertionError(f"{name} timed out")
                time.sleep(0.02)

        def hold(name, statement):
            return named(name, "BEGIN; " + statement + " SELECT pg_sleep(1.5); COMMIT;")

        with ThreadPoolExecutor(max_workers=3) as pool:
            first = pool.submit(hold, "tracking-holder", change(0, "a"))
            wait_for("tracking-holder", "wait_event='PgSleep'", first)
            competing = pool.submit(named, "tracking-competing", change(0, "b"))
            replay = pool.submit(named, "tracking-replay", change(0, "a"))
            wait_for("tracking-competing", "wait_event_type='Lock'", competing)
            wait_for("tracking-replay", "wait_event_type='Lock'", replay)
            receipt = json.loads(first.result())
            assert receipt["version"] == 1
            assert competing.result() == "409"
            assert json.loads(replay.result()) == receipt

            revoke = pool.submit(hold, "tracking-revoke-holder", change(1, None))
            wait_for("tracking-revoke-holder", "wait_event='PgSleep'", revoke)
            read = pool.submit(named, "tracking-public-reader",
                               "SELECT commerce.public_delivery_tracking(repeat('a',64));")
            wait_for("tracking-public-reader", "wait_event_type='Lock'", read)
            assert json.loads(revoke.result())["active"] is False
            assert read.result() == "404"
    finally:
        execute(f"DROP DATABASE {clone};", database)
    print("PASS tracking concurrent creation, replay and revocation")
