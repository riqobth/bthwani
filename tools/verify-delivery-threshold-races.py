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
        # Checkout must hold both policy heads until its evidence commits.
        fixture = (ROOT / "backend/internal/modules/commerce/testdata/delivery_threshold_checkout_verify.sql").read_text()
        query(fixture.split("DO $test$", 1)[0] + "COMMIT;")
        customer = "'00000000-0000-4000-8000-000000926001'"
        owner = "'00000000-0000-4000-8000-000000926002'"
        reviewer = "'00000000-0000-4000-8000-000000926003'"
        published = json.loads(query(f"SELECT merchants.publish_delivery_threshold_policy({reviewer},"
                                     "gen_random_uuid()," + str(version + 1) + ",true,true);"))
        configured = json.loads(query(f"SELECT merchants.save_store_delivery_thresholds({owner},926002,"
                                      f"gen_random_uuid(),0,{published['version']},'USD',200,400);"))
        request = "'00000000-0000-4000-8000-000000926099'"
        review = json.dumps({"version": configured["version"], "platformVersion": configured["platformVersion"]})
        with ThreadPoolExecutor(max_workers=2) as pool:
            holder = pool.submit(query, f"SET application_name='checkout-threshold-holder'; BEGIN; "
                f"SELECT commerce.save_checkout_attempt({customer},{request},jsonb_build_object("
                f"'requestId',{request}::uuid,'storeId',926002,'deliveryThresholdReview','{review}'::jsonb)); "
                f"SELECT commerce.create_order_with_tender({customer},926002,{request},ARRAY[926002::bigint],"
                "ARRAY[4],'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false); "
                "SELECT pg_sleep(1.5); COMMIT;")
            wait_for(sleeping("checkout-threshold-holder"), holder, "Checkout did not hold policy locks")
            revoke = pool.submit(query, f"SET application_name='checkout-threshold-revoke'; "
                f"SELECT merchants.publish_delivery_threshold_policy({reviewer},gen_random_uuid(),"
                f"{published['version']},false,true);")
            wait_for(blocked("checkout-threshold-revoke"), revoke, "Revocation did not wait for checkout")
            holder.result()
            if json.loads(revoke.result())["version"] != published["version"] + 1:
                raise RuntimeError("Concurrent checkout revocation failed")
        if query("SELECT EXISTS(SELECT FROM commerce.order_delivery_threshold_evidence e "
                 "JOIN commerce.orders o ON o.id=e.order_id WHERE o.request_id=" + request +
                 " AND e.free_threshold_met AND e.qualifying_minor=400);") != "t":
            raise RuntimeError("Concurrent checkout lost its captured threshold evidence")
        # First geofence publication waits for an in-flight checkout as well.
        query(f"SELECT commerce.close_checkout_attempt({customer},{request});")
        p = json.loads(query(f"SELECT merchants.publish_delivery_threshold_policy({reviewer},"
                             f"gen_random_uuid(),{published['version'] + 1},true,true);"))
        configured = json.loads(query(f"SELECT merchants.save_store_delivery_thresholds({owner},926002,"
                                      f"gen_random_uuid(),1,{p['version']},'USD',200,400);"))
        review = json.dumps({"version": configured["version"], "platformVersion": configured["platformVersion"]})
        request = "'00000000-0000-4000-8000-000000926098'"
        with ThreadPoolExecutor(max_workers=2) as pool:
            holder = pool.submit(query, f"SET application_name='base-fee-holder'; BEGIN; "
                f"SELECT commerce.save_checkout_attempt({customer},{request},jsonb_build_object("
                f"'requestId',{request}::uuid,'storeId',926002,'deliveryThresholdReview','{review}'::jsonb)); "
                f"SELECT commerce.create_order_with_tender({customer},926002,{request},ARRAY[926002::bigint],"
                "ARRAY[4],'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false); "
                "SELECT pg_sleep(1.5); COMMIT;")
            wait_for(sleeping("base-fee-holder"), holder, "Checkout did not hold the area lock")
            writer = pool.submit(query, "SET application_name='base-fee-writer'; "
                f"SELECT geography.set_service_area_geofence({reviewer},926002,'circle',15.3,44.2,"
                "5000,NULL,50,'USD',NULL);")
            wait_for(blocked("base-fee-writer"), writer, "First fee publication did not wait for checkout")
            holder.result()
            if json.loads(writer.result())["baseFeeMinor"] != 50:
                raise RuntimeError("Concurrent base fee publication failed")
        if query("SELECT EXISTS(SELECT FROM commerce.order_delivery_base_fees f "
                 "JOIN commerce.orders o ON o.id=f.order_id WHERE o.request_id=" + request +
                 " AND f.base_fee_minor IS NULL);") != "t":
            raise RuntimeError("Concurrent checkout lost the original base fee")
        if query(f"SELECT commerce.create_order_with_tender({customer},926002,gen_random_uuid(),"
                 "ARRAY[926002::bigint],ARRAY[4],'delivery',926002,'Address','Recipient','store',"
                 "NULL,NULL,NULL,'wallet',false);") != "-6":
            raise RuntimeError("Unfunded fee was accepted after publication")
    finally:
        sql(f"DROP DATABASE {clone};", database)
