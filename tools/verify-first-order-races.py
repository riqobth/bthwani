"""Verify competing first-order claims on independent PostgreSQL connections."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from threading import Barrier
import time


def verify(sql, template):
    database = "first_order_race"
    fixture = (Path(__file__).resolve().parents[1] /
               "backend/internal/modules/commerce/testdata/first_order_discount_verify.sql").read_text()
    setup = fixture[:fixture.index("DO $test$")]
    sql(f"CREATE DATABASE {database} TEMPLATE {template};", "stores")
    try:
        sql(setup + "COMMIT;", database)
        gate = Barrier(2)

        def checkout(n):
            gate.wait(timeout=15)
            return sql(f"""
              CREATE FUNCTION pg_temp.checkout() RETURNS text LANGUAGE plpgsql AS $$
              DECLARE result bigint; BEGIN
               result:=commerce.create_order_with_tender('00000000-0000-4000-8000-000000926001',
                926002,'00000000-0000-4000-8000-00000092608{n}',ARRAY[926002::bigint],ARRAY[1],
                'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
               RETURN CASE WHEN result>0 THEN 'accepted' ELSE result::text END;
              EXCEPTION WHEN serialization_failure THEN RETURN 'conflict'; END $$;
              SELECT pg_temp.checkout();
            """, database)

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(checkout, (1, 2)))
        if sorted(results) != ["accepted", "conflict"]:
            raise AssertionError(f"Competing first-order claims: {results}")
        if sql("""SELECT (SELECT count(*) FROM commerce.orders WHERE store_id=926002)=1
          AND (SELECT count(*) FROM promotions.order_redemptions WHERE store_id=926002
            AND first_order_scope='store' AND released_at IS NULL)=1;""", database) != "t":
            raise AssertionError("First-order claim or order leaked")
        print("PASS concurrent first-order claims")
        sql("""INSERT INTO identity.people(id) VALUES (926004);
          INSERT INTO identity.identity_links(provider_subject,person_id)
          VALUES ('00000000-0000-4000-8000-000000926004',926004);""", database)
        order = int(sql("""SELECT commerce.create_order_with_pickup(
          '00000000-0000-4000-8000-000000926004',926002,'00000000-0000-4000-8000-000000926090',
          ARRAY[926002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL);""", database))
        if order <= 0:
            raise AssertionError("Could not create ordinary order")
        sql(f"""SET session_replication_role=replica;
          UPDATE commerce.orders SET status='ready' WHERE id={order};""", database)
        with ThreadPoolExecutor(max_workers=1) as pool:
            holder = pool.submit(sql, """BEGIN;
              SET application_name='first_order_completion_holder';
              SELECT id FROM identity.people WHERE id=926004 FOR UPDATE;
              SELECT pg_sleep(3); COMMIT;""", database)
            deadline = time.monotonic() + 10
            while sql("""SELECT EXISTS(SELECT FROM pg_stat_activity
              WHERE application_name='first_order_completion_holder' AND wait_event='PgSleep');""", database) != "t":
                if holder.done() or time.monotonic() >= deadline:
                    raise AssertionError("Payer lock was not acquired")
                time.sleep(0.05)
            result = sql(f"""SET lock_timeout='200ms';
              CREATE FUNCTION pg_temp.complete_order() RETURNS text LANGUAGE plpgsql AS $$
              BEGIN
               UPDATE commerce.orders SET status='completed' WHERE id={order};
               RETURN 'unblocked';
              EXCEPTION WHEN lock_not_available THEN RETURN 'blocked'; END $$;
              SELECT pg_temp.complete_order();""", database)
            if result != "blocked":
                raise AssertionError("Completion did not serialize with payer lock")
            holder.result()
        if sql(f"""UPDATE commerce.orders SET status='completed' WHERE id={order};
          SELECT NOT promotions.first_order_eligible(926004,926002,'platform');""", database) != "t":
            raise AssertionError("Completed purchase did not end platform eligibility")
        print("PASS completion serializes with first-order payer claims")
    finally:
        sql(f"DROP DATABASE {database};", "stores")
