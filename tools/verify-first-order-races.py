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
        # Different Customers compete for one platform-funded budget.
        sql("""INSERT INTO identity.people(id) VALUES (926101),(926102);
          INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
          ('00000000-0000-4000-8000-000000926101',926101),
          ('00000000-0000-4000-8000-000000926102',926102);
          SELECT finance.propose_platform_offer('00000000-0000-4000-8000-000000926003',926002,
           '00000000-0000-4000-8000-000000926091','PLAT80','Platform first','fixed_minor',80,'USD',0,80,
           now()-interval '1 hour',now()+interval '1 day');
          SELECT finance.consent_platform_offer('00000000-0000-4000-8000-000000926002',926002,
           '00000000-0000-4000-8000-000000926091');
          SELECT finance.activate_platform_offer('00000000-0000-4000-8000-000000926003',
           '00000000-0000-4000-8000-000000926091','00000000-0000-4000-8000-000000926092',true);
        """, database)
        gate = Barrier(2)

        def platform_checkout(n):
            gate.wait(timeout=15)
            return sql(f"""
              CREATE FUNCTION pg_temp.platform_checkout() RETURNS text LANGUAGE plpgsql AS $$
              DECLARE result bigint; campaign bigint; subject uuid;
              BEGIN
               subject:=('00000000-0000-4000-8000-00000092610'||'{n}')::uuid;
               SELECT campaign_id INTO campaign FROM finance.platform_offer_versions
                WHERE id='00000000-0000-4000-8000-000000926091';
               PERFORM commerce.guard_checkout_attempt(subject,('00000000-0000-4000-8000-00000092611'||'{n}')::uuid,
                jsonb_build_object('storeId',926002,'automaticDiscountReview',
                 jsonb_build_object('campaignId',campaign,'code','PLAT80','discountMinor',80)));
               result:=commerce.create_order_with_tender(subject,926002,
                ('00000000-0000-4000-8000-00000092611'||'{n}')::uuid,ARRAY[926002::bigint],ARRAY[1],
                'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'PLAT80','wallet',false);
               RETURN CASE WHEN result>0 THEN 'accepted' ELSE result::text END;
              EXCEPTION WHEN serialization_failure THEN RETURN 'conflict'; END $$;
              SELECT pg_temp.platform_checkout();
            """, database)

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(platform_checkout, (1, 2)))
        if sorted(results) != ["accepted", "conflict"]:
            raise AssertionError(f"Competing platform budget claims: {results}")
        if sql("""SELECT (SELECT count(*) FROM finance.platform_offer_allocations)=1
          AND (SELECT spent_minor=80 AND NOT enabled FROM promotions.campaigns
           WHERE id=(SELECT campaign_id FROM finance.platform_offer_versions
            WHERE id='00000000-0000-4000-8000-000000926091'));""", database) != "t":
            raise AssertionError("Platform budget or allocation leaked")
        print("PASS concurrent platform-funded budget claims")
    finally:
        sql(f"DROP DATABASE {database};", "stores")
