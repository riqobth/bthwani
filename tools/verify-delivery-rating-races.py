"""Exercise concurrent rating writes against a disposable delivered order."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
import json


def verify(sql, database):
    clone = "delivery_rating_race"
    sql(f"CREATE DATABASE {clone} TEMPLATE {database};")
    try:
        def query(statement):
            return sql(statement, clone)

        query("""
          SET session_replication_role=replica;
          INSERT INTO identity.people(id) VALUES(943001),(943002);
          INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
           ('00000000-0000-4000-8000-000000943001',943001),('00000000-0000-4000-8000-000000943002',943002);
          INSERT INTO fulfillment.captains(person_id,active) VALUES(943002,true);
          INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,
            revision,handover_method,delivery_source,delivery_service_area_id,delivery_city_name,
            delivery_service_area_name,delivery_address,recipient_name) OVERRIDING SYSTEM VALUE VALUES
           (943003,'00000000-0000-4000-8000-000000943003',943001,943004,'completed','YER',1000,5,
            'delivery','bthwani',943005,'City','Area','Address','Recipient');
          INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES(943003,943002,'delivered');
          INSERT INTO fulfillment.events(order_id,revision,actor_id,action) VALUES(943003,5,943001,'receive');
        """)

        def race(commands):
            barrier = Barrier(len(commands))

            def execute(command):
                barrier.wait(timeout=20)
                return query("SELECT discovery.order_delivery_rating("
                             f"'00000000-0000-4000-8000-000000943001',943003,{command});")

            with ThreadPoolExecutor(max_workers=len(commands)) as pool:
                return list(pool.map(execute, commands))

        first = race(["4,NULL", "2,NULL"])
        assert first.count("409") == 1, first
        initial = json.loads(next(v for v in first if v != "409"))
        second = race(["1,1", "5,1"])
        assert second.count("409") == 1, second
        edited = json.loads(next(v for v in second if v != "409"))
        assert edited["revision"] == "2"
        assert query("SELECT score FROM discovery.delivery_rating_history WHERE order_id=943003 AND revision=1;") == str(initial["score"])
        replay = query("SELECT discovery.order_delivery_rating("
                       f"'00000000-0000-4000-8000-000000943001',943003,{edited['score']},1);")
        assert json.loads(replay) == edited
        print("PASS concurrent delivery rating creation, edits and replay")
    finally:
        sql(f"DROP DATABASE {clone};")
