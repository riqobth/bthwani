"""Verify order safety and serialized progress on a disposable database."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]
OP = "'00000000-0000-4000-8000-000000929003'"
CUSTOMER = "'00000000-0000-4000-8000-000000929001'"
MERCHANT = "'00000000-0000-4000-8000-000000929002'"


def verify(execute, database):
    clone = "order_safety_race"
    execute(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        sql = lambda statement: execute(statement, clone)
        sql((ROOT / "backend/internal/modules/merchants/testdata/store_suspension_fixture.sql").read_text())
        sql((ROOT / "backend/internal/modules/commerce/testdata/order_safety_verify.sql").read_text())
        sql((ROOT / "backend/internal/modules/fulfillment/testdata/order_safety_location_verify.sql").read_text())
        sql((ROOT / "backend/internal/modules/commerce/testdata/order_safety_batch_verify.sql").read_text())
        sql((ROOT / "backend/internal/modules/commerce/testdata/order_safety_item_changes_verify.sql").read_text())
        sql((ROOT / "backend/internal/modules/fulfillment/testdata/store_custody_return_verify.sql").read_text())

        def wait(name, event, future):
            deadline = time.monotonic() + 10
            while sql(f"SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='{name}' AND {event});") != "t":
                if future.done():
                    future.result()
                    raise AssertionError(f"{name} finished before reaching {event}")
                if time.monotonic() > deadline:
                    raise AssertionError(f"{name} did not reach {event}")
                time.sleep(.02)

        def named(name, statement):
            return sql(f"SET application_name='{name}'; SET ROLE scope_runtime; " + statement)

        def hold(name, statement):
            return named(name, "BEGIN; " + statement + " SELECT pg_sleep(1.5); COMMIT;")

        order = int(sql(f"SELECT commerce.create_order_with_tender({CUSTOMER},929002,gen_random_uuid(),"
                        "ARRAY[929002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);"))
        assert order > 0
        with ThreadPoolExecutor(max_workers=3) as pool:
            held = pool.submit(hold, "safety-holder",
                               f"SELECT commerce.command_order_safety({OP},{order},0,gen_random_uuid(),'hold','Review');")
            wait("safety-holder", "wait_event='PgSleep'", held)
            progress = pool.submit(named, "safety-progress",
                f"DO $$ BEGIN PERFORM commerce.transition_store_order({MERCHANT},929002,{order},2,'accept'); "
                "RAISE EXCEPTION 'Progress bypassed safety'; EXCEPTION WHEN SQLSTATE 'BS002' THEN NULL; END $$;")
            wait("safety-progress", "wait_event_type='Lock'", progress)
            held.result()
            progress.result()
            assert sql(f"SELECT status FROM commerce.orders WHERE id={order};") == "pending"
            assert sql(f"SELECT commerce.order_safety_active({order});") == "t"
        print("PASS order safety authorization, finance, recovery and serialized progress")
    finally:
        execute(f"DROP DATABASE {clone} WITH (FORCE);", database)
