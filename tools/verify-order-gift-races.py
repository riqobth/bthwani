"""Verify concurrent gift checkout attempts retain one immutable reviewed message."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from threading import Barrier

ROOT = Path(__file__).resolve().parents[1]


def verify(sql, database):
    clone = "order_gift_race"
    sql(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        def query(statement):
            return sql(statement, clone)

        checkout = (ROOT / "backend/internal/modules/commerce/testdata/checkout_saleable_verify.sql").read_text()
        query(checkout.split("\nBEGIN;", 1)[0])
        subject = "'00000000-0000-4000-8000-000000902001'"
        key = "'00000000-0000-4000-8000-000000902099'"
        barrier = Barrier(2)

        def review(message):
            return (f"jsonb_build_object('requestId',{key}::text,'storeId',902002,"
                    f"'gift',jsonb_build_object('message','{message}'))")

        def save(message):
            barrier.wait(timeout=10)
            return query(f"SET ROLE scope_runtime; SELECT commerce.save_checkout_attempt({subject},{key},{review(message)});")

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(save, ("First", "Second")))
        assert sorted(results) == ["-1", "1"], results
        winner = ("First", "Second")[results.index("1")]
        loser = ("Second", "First")[results.index("1")]
        query("UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2 "
              "WHERE root_stock_id='00000000-0000-4000-8000-000000902006';")
        query(f"""DO $race$ DECLARE target bigint; BEGIN
          target:=commerce.create_order_with_tender({subject},902002,{key},ARRAY[902002::bigint],
           ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
          IF target<=0 OR commerce.bind_order_gift({subject},target,{key},{review(winner)})<>1
          THEN RAISE EXCEPTION 'Gift creation failed'; END IF;
        END $race$;""")
        order = query(f"SELECT id FROM commerce.orders WHERE request_id={key};")
        assert int(order) > 0, order
        assert query(f"SELECT commerce.bind_order_gift({subject},{order},{key},{review(winner)});") == "1"
        assert query(f"SELECT commerce.bind_order_gift({subject},{order},{key},{review(loser)});") == "-1"
        assert query(f"SELECT commerce.bind_order_gift({subject},{order},{key},{review(winner)});") == "1"
        assert query(f"SELECT gift->>'message' FROM commerce.customer_order_gifts "
                     f"WHERE provider_subject={subject} AND order_id={order};") == winner
    finally:
        sql(f"DROP DATABASE {clone};", database)
