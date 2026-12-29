"""Verify preparation estimate snapshots, competing edits and manager revocation."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]


def verify(sql, database):
    clone = "store_preparation_estimate_race"
    sql(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        def query(statement):
            return sql(statement, clone)

        fixture = (ROOT / "backend/internal/modules/merchants/testdata/store_preparation_estimate_verify.sql").read_text()
        query(fixture.split("DO $test$", 1)[0] + "COMMIT;")
        owner = "'00000000-0000-4000-8000-000000929002'"
        manager = "'00000000-0000-4000-8000-000000929004'"
        customer = "'00000000-0000-4000-8000-000000929001'"

        def key(number):
            return f"'00000000-0000-4000-8000-000000{number}'"

        def save(subject, request, revision, minutes):
            return (f"SELECT merchants.save_store_preparation_estimate({subject},929002,"
                    f"{request},{revision},{minutes});")

        def checkout(request):
            return (f"SELECT commerce.create_order_with_tender({customer},929002,{request},"
                    "ARRAY[929002::bigint],ARRAY[1],'delivery',929002,'Address','Recipient',"
                    "'store',NULL,NULL,NULL,'wallet',false);")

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

        with ThreadPoolExecutor(max_workers=4) as pool:
            order_key = key(929091)
            first = key(929092)
            holder = pool.submit(query, "SET application_name='estimate-checkout-holder'; SET ROLE scope_runtime; "
                                 "BEGIN; " + checkout(order_key) + " SELECT pg_sleep(1.5); COMMIT;")
            wait_for(sleeping("estimate-checkout-holder"), holder, "Checkout did not retain the estimate lock")
            writer = pool.submit(query, "SET application_name='estimate-writer'; SET ROLE scope_runtime; "
                                 + save(manager, first, 0, 15))
            wait_for(blocked("estimate-writer"), writer, "Estimate write did not wait for checkout")
            original = holder.result()
            if int(original) <= 0 or json.loads(writer.result())["revision"] != "1":
                raise RuntimeError("Initial checkout or estimate write failed")
            if query(f"SELECT revision||':'||coalesce(minutes::text,'none') "
                     f"FROM commerce.order_store_preparation_estimates WHERE order_id={original};") != "0:none":
                raise RuntimeError("Checkout lost the original unset estimate")

            request = key(929093)
            holder = pool.submit(query, "SET application_name='estimate-publish-holder'; SET ROLE scope_runtime; "
                                 "BEGIN; " + save(manager, request, 1, 25) + " SELECT pg_sleep(1.5); COMMIT;")
            wait_for(sleeping("estimate-publish-holder"), holder, "Estimate publication did not hold its lock")
            replay = pool.submit(query, "SET application_name='estimate-replay'; SET ROLE scope_runtime; "
                                 + save(manager, request, 1, 25))
            competing = pool.submit(query, "SET application_name='estimate-competing'; SET ROLE scope_runtime; "
                                    + save(owner, key(929094), 1, 30))
            order = pool.submit(query, "SET application_name='estimate-blocked-order'; SET ROLE scope_runtime; "
                                + checkout(key(929095)))
            wait_for(blocked("estimate-replay"), replay, "Replay did not wait for publication")
            wait_for(blocked("estimate-competing"), competing, "Competing write did not wait")
            wait_for(blocked("estimate-blocked-order"), order, "Checkout did not wait for publication")
            receipt = json.loads(holder.result())
            if receipt["revision"] != "2" or json.loads(replay.result()) != receipt or competing.result() != "409":
                raise RuntimeError("Estimate replay or compare-and-swap failed")
            new_order = int(order.result())
            if new_order <= 0 or query("SELECT revision||':'||minutes FROM "
                                      f"commerce.order_store_preparation_estimates WHERE order_id={new_order};") != "2:25":
                raise RuntimeError("Checkout did not capture the committed estimate")

            # A manager may also be the Customer. Checkout locks that Person
            # before the estimate; the edit must wait on the Person first.
            same_person_order = (f"SELECT commerce.create_order_with_tender({manager},929002,{key(929097)},"
                                 "ARRAY[929002::bigint],ARRAY[1],'delivery',929002,'Address','Recipient',"
                                 "'store',NULL,NULL,NULL,'wallet',false);")
            holder = pool.submit(query, "SET application_name='estimate-person-holder'; BEGIN; "
                                 "DO $$ BEGIN PERFORM 1 FROM identity.people WHERE id=929004 FOR UPDATE; END $$; "
                                 "SELECT pg_sleep(1.5); " + same_person_order + " COMMIT;")
            wait_for(sleeping("estimate-person-holder"), holder, "Checkout did not lock its Customer")
            writer = pool.submit(query, "SET application_name='estimate-person-writer'; SET ROLE scope_runtime; "
                                 + save(manager, key(929098), 2, 35))
            wait_for(blocked("estimate-person-writer"), writer, "Manager edit did not wait for the Customer Person")
            same_order = int(holder.result())
            if same_order <= 0 or json.loads(writer.result())["revision"] != "3":
                raise RuntimeError("Same-Person checkout or estimate edit failed")
            if query("SELECT revision||':'||minutes FROM "
                     f"commerce.order_store_preparation_estimates WHERE order_id={same_order};") != "2:25":
                raise RuntimeError("Same-Person checkout captured a later estimate")

            revoke = pool.submit(query, "SET application_name='estimate-revoke-holder'; BEGIN; "
                                 f"SELECT identity.staff_request({owner},'revoke',929002,"
                                 "(SELECT id FROM identity.staff_invitations WHERE store_id=929002 "
                                 "AND person_id=929004 AND decision='accepted'),"
                                 f"jsonb_build_object('requestId',{key(929095)}::uuid,'expectedRevision',2)); "
                                 "SELECT pg_sleep(1.5); COMMIT;")
            wait_for(sleeping("estimate-revoke-holder"), revoke, "Revocation did not hold the manager grant")
            writer = pool.submit(query, "SET application_name='estimate-revoked-writer'; SET ROLE scope_runtime; "
                                 + save(manager, key(929096), 3, 40))
            wait_for(blocked("estimate-revoked-writer"), writer, "Manager write did not wait for revocation")
            revoke.result()
            if writer.result() != "404":
                raise RuntimeError("Revoked manager updated the estimate")

        if query("SELECT count(*) FROM merchants.store_preparation_estimates WHERE store_id=929002;") != "3":
            raise RuntimeError("Concurrent edits created extra estimate versions")
        if query("SET ROLE scope_runtime; " + checkout(order_key)) != original:
            raise RuntimeError("Order replay changed after estimate publication")
        if query(f"SELECT revision||':'||coalesce(minutes::text,'none') FROM "
                 f"commerce.order_store_preparation_estimates WHERE order_id={original};") != "0:none":
            raise RuntimeError("Original order estimate changed")
    finally:
        sql(f"DROP DATABASE {clone};", database)
