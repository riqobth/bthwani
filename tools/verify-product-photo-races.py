"""Verify product photo decisions serialize with removal and rating changes."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
import json


def verify(sql, database):
    clone = "product_photo_race"
    sql(f"CREATE DATABASE {clone} TEMPLATE {database};")
    try:
        def query(statement):
            return sql(statement, clone)

        query("""
          BEGIN; SET LOCAL session_replication_role=replica;
          INSERT INTO identity.people(id) VALUES(946001),(946002);
          INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
            ('00000000-0000-4000-8000-000000946001',946001),
            ('00000000-0000-4000-8000-000000946002',946002);
          INSERT INTO operators.operators(id,person_id,state) VALUES(946002,946002,'active');
          INSERT INTO merchants.stores(id,name) VALUES(946003,'Synthetic photo store');
          INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE
            VALUES(946004,'Synthetic product',946003);
          INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
            OVERRIDING SYSTEM VALUE VALUES(946005,'00000000-0000-4000-8000-000000946005',946001,946003,'completed','YER',100);
          INSERT INTO discovery.product_ratings(order_id,product_id,customer_id,score) VALUES(946005,946004,946001,4);
          INSERT INTO discovery.review_photo_subjects(product_order_id,product_id) VALUES(946005,946004);
          COMMIT;
        """)
        customer = "'00000000-0000-4000-8000-000000946001'"
        operator = "'00000000-0000-4000-8000-000000946002'"
        image = "decode('ffd8ff000102030405060708090a0b0c','hex')"
        def photo(action, revision, text_revision, actor=customer):
            if actor == customer:
                return (f"discovery.product_review_photo({actor},946005,946004,'customer','{action}',"
                        f"gen_random_uuid(),{revision},{text_revision},{image if action=='upload' else 'NULL'},NULL,"
                        f"{'true' if action=='upload' else 'NULL'})")
            return (f"discovery.product_review_photo({actor},{sid},NULL,'operator','{action}',"
                    f"gen_random_uuid(),{revision},{text_revision},NULL,'Approved',NULL)")
        state = json.loads(query(f"SELECT discovery.product_review_photo({customer},946005,946004,"
                                 "'customer','read',NULL,NULL,NULL,NULL,NULL,NULL);"))
        sid = state["reviewId"]
        query("SELECT " + photo("upload", 0, 1) + ";")
        query("SELECT " + photo("approve", 1, 1, operator) + ";")
        query("SELECT " + photo("upload", 2, 1) + ";")

        def race(statements):
            barrier = Barrier(len(statements))
            def execute(statement):
                barrier.wait(timeout=20)
                return query(statement)
            with ThreadPoolExecutor(max_workers=len(statements)) as pool:
                return list(pool.map(execute, statements))

        results = race(["SELECT " + photo("approve", 3, 1, operator) + ";",
                        "SELECT " + photo("remove", 3, 1) + ";"])
        assert results.count("409") == 1, results
        state = json.loads(query(f"SELECT discovery.product_review_photo({customer},946005,946004,"
                                 "'customer','read',NULL,NULL,NULL,NULL,NULL,NULL);"))
        assert not state["candidate"] and state["revision"] == "4", state
        # If approval won, remove the resulting publication before the next race.
        if state["published"]:
            query("SELECT " + photo("remove", 4, 1) + ";")
            state["revision"] = "5"
        revision = int(state["revision"])
        results = race(["SELECT " + photo("upload", revision, 1) + ";",
                        "UPDATE discovery.product_ratings SET score=3,revision=2 WHERE order_id=946005 AND product_id=946004;"])
        final = json.loads(query(f"SELECT discovery.product_review_photo({customer},946005,946004,"
                                 "'customer','read',NULL,NULL,NULL,NULL,NULL,NULL);"))
        assert final["textRevision"] == "2" and not final["candidate"], (results, final)
        print("PASS product photo approval/removal and rating edit races")
    finally:
        sql(f"DROP DATABASE {clone};")
