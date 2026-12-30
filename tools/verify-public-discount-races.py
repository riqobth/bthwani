"""Exercise the public checkout budget fence on independent database connections."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from threading import Barrier
import time


def verify(sql, template):
    database = "public_discount_race"
    fixture = (Path(__file__).resolve().parents[1] /
               "backend/internal/modules/commerce/testdata/public_discount_checkout_verify.sql").read_text()
    setup = fixture[:fixture.index("DO $test$")]
    sql(f"CREATE DATABASE {database} TEMPLATE {template};", "stores")
    try:
        sql(setup + """
          UPDATE promotions.campaigns SET enabled=false WHERE store_id=926002 AND id<>926011;
          COMMIT;
        """, database)
        gate = Barrier(2)

        def checkout(n):
            customer = f"00000000-0000-4000-8000-00000092600{1 if n == 1 else 3}"
            request = f"00000000-0000-4000-8000-00000092607{n}"
            gate.wait(timeout=15)
            return sql(f"""
              CREATE FUNCTION pg_temp.checkout() RETURNS text LANGUAGE plpgsql AS $$
              DECLARE result bigint; BEGIN
               PERFORM commerce.save_checkout_attempt('{customer}','{request}',
                jsonb_build_object('requestId','{request}','storeId',926002,'automaticDiscountReview',
                 jsonb_build_object('campaignId',926011,'code','AUTO60','discountMinor',60)));
               result:=commerce.create_order_with_tender('{customer}',926002,'{request}',ARRAY[926002::bigint],ARRAY[2],
                'delivery',926002,'Address','Recipient','store',NULL,NULL,'AUTO60','wallet',false);
               RETURN CASE WHEN result>0 THEN 'accepted' ELSE result::text END;
              EXCEPTION WHEN serialization_failure THEN RETURN 'conflict'; END $$;
              SELECT pg_temp.checkout();
            """, database)

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(checkout, (1, 2)))
        if sorted(results) != ["accepted", "conflict"]:
            raise AssertionError(f"Public discount race returned {results}")
        if sql("""SELECT spent_minor=60 AND
          (SELECT count(*) FROM promotions.order_redemptions WHERE campaign_id=926011)=1
          AND (SELECT count(*) FROM commerce.orders WHERE store_id=926002)=1
          FROM promotions.campaigns WHERE id=926011;""", database) != "t":
            raise AssertionError("Public discount race did not preserve the budget and order")
        print("PASS concurrent public discount checkout and budget fence")
        # A campaign may be created while a private-code checkout waits for
        # the coupon lock. Classification must see the committed campaign.
        for n in (1, 2):
            customer = f"00000000-0000-4000-8000-00000092600{1 if n == 1 else 3}"
            sql(f"SELECT commerce.close_checkout_attempt('{customer}','00000000-0000-4000-8000-00000092607{n}');", database)
        with ThreadPoolExecutor(max_workers=2) as pool:
            holder = pool.submit(sql, """
              SET application_name='discount-campaign-holder'; BEGIN;
              SELECT promotions.create_campaign_with_budget('00000000-0000-4000-8000-000000926002',
               926002,926002,'New public',now()-interval '1 hour',now()+interval '1 day',false,NULL,NULL);
              SELECT pg_advisory_xact_lock(926080); SELECT pg_sleep(2); COMMIT;
            """, database)
            deadline = time.monotonic() + 12
            while sql("SELECT pg_try_advisory_xact_lock(926080);", database) != "f":
                if holder.done() or time.monotonic() > deadline:
                    raise AssertionError("Campaign holder did not acquire its lock")
                time.sleep(0.02)
            contender = pool.submit(sql, """
              SET application_name='discount-private-contender';
              CREATE FUNCTION pg_temp.private_checkout() RETURNS text LANGUAGE plpgsql AS $$
              DECLARE result bigint; BEGIN
               PERFORM commerce.save_checkout_attempt('00000000-0000-4000-8000-000000926001',
                '00000000-0000-4000-8000-000000926073',jsonb_build_object(
                'requestId','00000000-0000-4000-8000-000000926073','storeId',926002,'couponCode','FREE'));
               result:=commerce.create_order_with_tender('00000000-0000-4000-8000-000000926001',
                926002,'00000000-0000-4000-8000-000000926073',ARRAY[926002::bigint],ARRAY[2],
                'delivery',926002,'Address','Recipient','store',NULL,NULL,'FREE','wallet',false);
               RETURN result::text;
              EXCEPTION WHEN serialization_failure THEN RETURN 'conflict'; END $$;
              SELECT pg_temp.private_checkout();
            """, database)
            while sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='discount-private-contender' AND wait_event_type='Lock');", database) != "t":
                if contender.done() or time.monotonic() > deadline:
                    raise AssertionError("Private checkout did not wait for campaign classification")
                time.sleep(0.02)
            holder.result()
            if contender.result() != "conflict":
                raise AssertionError("New public campaign was redeemed as a private code")
        if sql("SELECT count(*) FROM commerce.orders WHERE request_id='00000000-0000-4000-8000-000000926073';", database) != "0":
            raise AssertionError("Rejected private checkout persisted an order")

    finally:
        sql(f"DROP DATABASE {database};", "stores")
