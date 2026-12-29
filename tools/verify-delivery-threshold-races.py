"""Verify threshold write serialization and platform revocation in a disposable clone."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]


def verify(sql, database):
    clone = "delivery_threshold_race"
    sql(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        def query(statement):
            return sql(statement, clone)

        fixture = (ROOT / "backend/internal/modules/merchants/testdata/store_delivery_threshold_verify.sql").read_text()
        query(fixture.split("DO $test$", 1)[0] + "COMMIT;")
        operator = "'00000000-0000-4000-8000-000000925001'"
        merchant = "'00000000-0000-4000-8000-000000925002'"
        policy = json.loads(query(f"SET ROLE scope_runtime; SELECT merchants.publish_delivery_threshold_policy("
                                  f"{operator},gen_random_uuid(),0,true,true);"))
        version = policy["version"]

        def wait_for(statement, future, message):
            deadline = time.monotonic() + 10
            while query(statement) != "t":
                if future.done():
                    future.result()
                    raise RuntimeError(message)
                if time.monotonic() >= deadline:
                    raise RuntimeError(message)
                time.sleep(0.02)

        def sleeping(name):
            return ("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='" + name +
                    "' AND wait_event='PgSleep');")

        def blocked(name):
            return ("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='" + name +
                    "' AND wait_event_type='Lock');")

        with ThreadPoolExecutor(max_workers=3) as pool:
            holder = pool.submit(query, f"SET application_name='threshold-holder'; SET ROLE scope_runtime; BEGIN; "
                f"SELECT merchants.save_store_delivery_thresholds({merchant},925002,gen_random_uuid(),0,"
                f"{version},'USD',100,500); SELECT pg_sleep(1.5); COMMIT;")
            wait_for(sleeping("threshold-holder"), holder, "Store writer did not hold its locks")
            competitor = pool.submit(query, f"SET application_name='threshold-competitor'; SET ROLE scope_runtime; "
                f"SELECT merchants.save_store_delivery_thresholds({merchant},925002,gen_random_uuid(),0,"
                f"{version},'USD',101,500);")
            wait_for(blocked("threshold-competitor"), competitor, "Concurrent Store writer did not wait")
            holder.result()
            if competitor.result() != "409":
                raise RuntimeError("Concurrent Store writer replaced a newer revision")
            holder = pool.submit(query, f"SET application_name='threshold-holder'; SET ROLE scope_runtime; BEGIN; "
                f"SELECT merchants.save_store_delivery_thresholds({merchant},925002,gen_random_uuid(),1,"
                f"{version},'USD',110,500); SELECT pg_sleep(1.5); COMMIT;")
            wait_for(sleeping("threshold-holder"), holder, "Store revision did not hold the policy lock")
            revoke = pool.submit(query, f"SET application_name='threshold-revoke'; SET ROLE scope_runtime; "
                f"SELECT merchants.publish_delivery_threshold_policy({operator},gen_random_uuid(),{version},false,true);")
            wait_for(blocked("threshold-revoke"), revoke, "Platform revocation did not wait for Store save")
            holder.result()
            if json.loads(revoke.result())["version"] != version + 1:
                raise RuntimeError("Platform revocation failed")
        result = json.loads(query(f"SET ROLE scope_runtime; SELECT merchants.owner_store_delivery_thresholds({merchant},925002);"))
        if result["version"] != 2 or result["minimumMinor"] != 110 or result["effectiveMinimumMinor"] is not None:
            raise RuntimeError("Concurrent policy revocation left an effective minimum")
    finally:
        sql(f"DROP DATABASE {clone};", database)
