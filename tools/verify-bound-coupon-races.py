"""Verify single-use recipient codes across independent database connections."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from threading import Barrier


def verify(sql, template):
    database = "bound_coupon_race"
    fixture = (Path(__file__).resolve().parents[1] /
               "backend/internal/modules/promotions/testdata/customer_bound_coupon_verify.sql").read_text()
    setup = fixture[:fixture.index("DO $test$")]
    sql(f"CREATE DATABASE {database} TEMPLATE {template};", "stores")
    try:
        sql(setup + """
          SELECT promotions.issue_customer_coupon_code('00000000-0000-4000-8000-000000932001',
           932002,sha256(convert_to('synthetic secret','UTF8')));
          COMMIT;""", database)
        gate = Barrier(2)

        def create(n):
            gate.wait(timeout=15)
            return sql(f"""
              SELECT CASE WHEN jsonb_typeof(q)='object' THEN 'created' ELSE q::text END
              FROM (SELECT promotions.create_bound_store_coupon('00000000-0000-4000-8000-000000932002',
               932002,'PRIVATE{n}','Private offer','fixed_minor',50,'USD',0,NULL,true,NULL,NULL,false,
               '00000000-0000-4000-8000-00000093207{n}',sha256(convert_to('synthetic secret','UTF8'))) q) x;
            """, database)

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(create, (1, 2)))
        if sorted(results) != ["409", "created"]:
            raise AssertionError(f"Competing recipient claims: {results}")
        if sql("""SELECT count(*)=1 FROM promotions.coupons
          WHERE store_id=932002 AND bound_person_id=932001;""", database) != "t":
            raise AssertionError("Recipient code was consumed more than once")
        print("PASS concurrent customer-bound coupon creation")
    finally:
        sql(f"DROP DATABASE {database};", "stores")
