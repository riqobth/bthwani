"""Verify concurrent product rating commands in a disposable database clone."""
from concurrent.futures import ThreadPoolExecutor
import json
from threading import Barrier


def verify(sql, database):
    clone = "product_rating_race"
    sql(f"CREATE DATABASE {clone} TEMPLATE {database};")
    try:
        def query(statement):
            return sql(statement, clone)

        customer = "'00000000-0000-4000-8000-000000902001'"
        query("UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2 "
              "WHERE root_stock_id='00000000-0000-4000-8000-000000902006';")
        order = int(query(f"SELECT commerce.create_order_on_stock_typed({customer},902002,gen_random_uuid(),"
                          "ARRAY[902002::bigint],ARRAY[1],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);"))
        assert order > 0
        query(f"SET session_replication_role=replica; UPDATE commerce.orders SET status='completed' WHERE id={order};")

        def race(commands):
            barrier = Barrier(len(commands))

            def execute(command):
                barrier.wait(timeout=20)
                return query(f"SELECT discovery.order_product_ratings({customer},{order},902003,{command});")

            with ThreadPoolExecutor(max_workers=len(commands)) as pool:
                return list(pool.map(execute, commands))

        results = race(["4,NULL", "2,NULL"])
        assert sum(value == "409" for value in results) == 1, results
        first = json.loads(next(value for value in results if value != "409"))["items"][0]
        assert first["revision"] == "1"
        results = race(["1,1", "5,1"])
        assert sum(value == "409" for value in results) == 1, results
        edited = json.loads(next(value for value in results if value != "409"))["items"][0]
        assert edited["revision"] == "2"
        assert query(f"SELECT score FROM discovery.product_rating_history WHERE order_id={order} "
                     "AND product_id=902003 AND revision=1;") == str(first["score"])
        assert json.loads(query(f"SELECT discovery.order_product_ratings({customer},{order},902003,"
                                f"{edited['score']},1);"))["items"][0] == edited
        print("PASS concurrent product rating creation, edits and replay")
    finally:
        sql(f"DROP DATABASE {clone};")
