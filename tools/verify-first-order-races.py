"""Verify competing first-order claims on independent PostgreSQL connections."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from threading import Barrier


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
    finally:
        sql(f"DROP DATABASE {database};", "stores")
