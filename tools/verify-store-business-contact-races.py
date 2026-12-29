"""Verify Store contact publication serializes with checkout and owner revocation."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]


def verify(sql, database):
    clone = "store_business_contact_race"
    sql(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        def query(statement):
            return sql(statement, clone)

        query("CREATE TABLE public.contact_race_gates (name text PRIMARY KEY, released boolean NOT NULL); "
              "GRANT SELECT ON public.contact_race_gates TO scope_runtime; "
              "INSERT INTO public.contact_race_gates SELECT n,false FROM unnest(ARRAY['checkout','publish','person','revoke']) n;")

        def gate(name):
            return (" DO $gate$ DECLARE deadline timestamptz:=clock_timestamp()+interval '30 seconds'; BEGIN "
                    f"WHILE NOT (SELECT released FROM public.contact_race_gates WHERE name='{name}') LOOP "
                    "IF clock_timestamp()>deadline THEN RAISE EXCEPTION 'Race gate timed out'; END IF; "
                    "PERFORM pg_sleep(0.02); END LOOP; END $gate$; ")

        def release(name):
            query(f"UPDATE public.contact_race_gates SET released=true WHERE name='{name}';")

        fixture = (ROOT / "backend/internal/modules/merchants/testdata/store_business_contact_verify.sql").read_text()
        query(fixture.split("DO $test$", 1)[0] + "COMMIT;")
        owner = "'00000000-0000-4000-8000-000000928002'"
        customer = "'00000000-0000-4000-8000-000000928001'"

        def key(number):
            return f"'00000000-0000-4000-8000-000000{number}'"

        def save(request, revision, contact_only):
            return (f"SELECT merchants.set_store_business_contact({owner},928002,{request},{revision},"
                    f"{contact_only},'+967771234567',NULL);")

        def checkout(request, subject=customer):
            return (f"SELECT commerce.create_order_with_tender({subject},928002,{request},"
                    "ARRAY[928002::bigint],ARRAY[1],'delivery',928002,'Address','Recipient',"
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
            order_key = key(928081)
            first_request = key(928082)
            holder = pool.submit(query, "SET application_name='contact-checkout-holder'; SET ROLE scope_runtime; "
                                 "BEGIN; " + checkout(order_key) + gate("checkout") + "COMMIT;")
            wait_for(sleeping("contact-checkout-holder"), holder, "Checkout did not hold the Store contact lock")
            writer = pool.submit(query, "SET application_name='contact-writer'; SET ROLE scope_runtime; "
                                 + save(first_request, 0, "true"))
            wait_for(blocked("contact-writer"), writer, "Contact publication did not wait for checkout")
            release("checkout")
            original = holder.result()
            if int(original) <= 0 or json.loads(writer.result())["revision"] != "1":
                raise RuntimeError("Initial checkout or contact publication failed")
            if query("SET ROLE scope_runtime; " + checkout(order_key)) != original:
                raise RuntimeError("Contact-only publication changed an existing order replay")
            if query("SET ROLE scope_runtime; " + checkout(key(928083))) != "-6":
                raise RuntimeError("Contact-only Store accepted a new order")

            # Reopen once, then race a new contact-only publication against a checkout,
            # a conflicting writer and an exact replay of that publication.
            if json.loads(query("SET ROLE scope_runtime; " + save(key(928084), 1, "false")))["revision"] != "2":
                raise RuntimeError("Store could not reopen")
            request = key(928085)
            holder = pool.submit(query, "SET application_name='contact-publish-holder'; SET ROLE scope_runtime; "
                                 "BEGIN; " + save(request, 2, "true") + gate("publish") + "COMMIT;")
            wait_for(sleeping("contact-publish-holder"), holder, "Publication did not hold its lock")
            replay = pool.submit(query, "SET application_name='contact-replay'; SET ROLE scope_runtime; "
                                 + save(request, 2, "true"))
            competing = pool.submit(query, "SET application_name='contact-competing'; SET ROLE scope_runtime; "
                                    + save(key(928086), 2, "false"))
            order = pool.submit(query, "SET application_name='contact-blocked-order'; SET ROLE scope_runtime; "
                                + checkout(key(928087)))
            wait_for(blocked("contact-replay"), replay, "Replay did not wait for publication")
            wait_for(blocked("contact-competing"), competing, "Competing update did not wait")
            wait_for(blocked("contact-blocked-order"), order, "Checkout did not wait for publication")
            release("publish")
            receipt = json.loads(holder.result())
            if receipt["revision"] != "3" or json.loads(replay.result()) != receipt:
                raise RuntimeError("Contact publication replay changed the receipt")
            if competing.result() != "409" or order.result() != "-6":
                raise RuntimeError("Stale write or checkout bypassed contact-only publication")

            # A person may be both Customer and Store owner. Hold the checkout's
            # Person lock before starting publication, then let checkout proceed.
            if json.loads(query("SET ROLE scope_runtime; " + save(key(928089), 3, "false")))["revision"] != "4":
                raise RuntimeError("Store could not reopen for same-person checkout")
            holder = pool.submit(query, "SET application_name='contact-same-person-checkout'; BEGIN; "
                                 "DO $$ BEGIN PERFORM id FROM identity.people WHERE id=928002 FOR UPDATE; END $$; "
                                 "SET ROLE scope_runtime; " + gate("person") +
                                 checkout(key(928090), owner) + " COMMIT;")
            wait_for(sleeping("contact-same-person-checkout"), holder, "Same-person checkout did not lock the Person")
            writer = pool.submit(query, "SET application_name='contact-same-person-writer'; SET ROLE scope_runtime; "
                                 + save(key(928091), 4, "true"))
            wait_for(blocked("contact-same-person-writer"), writer, "Same-person publication did not wait for checkout")
            release("person")
            same_person_order = int(holder.result())
            if same_person_order <= 0 or json.loads(writer.result())["revision"] != "5":
                raise RuntimeError("Same-person checkout or contact publication failed")
            if query("SET ROLE scope_runtime; " + checkout(key(928090), owner)) != str(same_person_order):
                raise RuntimeError("Same-person checkout replay changed")

            revoke = pool.submit(query, "SET application_name='contact-revoke-holder'; BEGIN; "
                                 "UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() "
                                 "WHERE person_id=928002 AND store_id=928002; " + gate("revoke") + "COMMIT;")
            wait_for(sleeping("contact-revoke-holder"), revoke, "Revocation did not hold its grant")
            writer = pool.submit(query, "SET application_name='contact-revoked-writer'; SET ROLE scope_runtime; "
                                 + save(key(928088), 5, "false"))
            wait_for(blocked("contact-revoked-writer"), writer, "Contact write did not wait for revocation")
            release("revoke")
            revoke.result()
            if writer.result() != "404":
                raise RuntimeError("Revoked Store owner updated public contact")
        if query("SELECT contact_only FROM merchants.store_business_contact_versions "
                 "WHERE store_id=928002 ORDER BY revision DESC LIMIT 1;") != "t":
            raise RuntimeError("Revoked write changed the published Store")
        if query("SELECT count(*) FROM merchants.store_business_contact_versions WHERE store_id=928002;") != "5":
            raise RuntimeError("Concurrent contact writes created extra versions")
    finally:
        sql(f"DROP DATABASE {clone};", database)
