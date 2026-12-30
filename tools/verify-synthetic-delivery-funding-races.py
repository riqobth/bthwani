"""Verify the synthetic funding cap under independent transactions."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier


def verify(sql, template):
    database = "synthetic_delivery_funding_race"
    sql(f"CREATE DATABASE {database} TEMPLATE {template};", "stores")
    try:
        sql("""SET session_replication_role=replica;
          INSERT INTO identity.people(id) VALUES(930011),(930012);
          INSERT INTO identity.identity_links(provider_subject,person_id)
           VALUES('00000000-0000-4000-8000-000000930012',930012);
          INSERT INTO operators.operators(id,person_id,state) VALUES(930012,930012,'active');
          INSERT INTO merchants.stores(id,name) VALUES(930011,'Synthetic race Store');
          INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method,
           delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name)
           SELECT n,gen_random_uuid(),930011,930011,'pending','YER',1000,'delivery',930011,'City','Area','Address','Recipient'
           FROM generate_series(930111,930112) n;
          SET session_replication_role=origin;
          INSERT INTO finance.synthetic_delivery_budgets VALUES('local-delivery-subscription-v1','YER');
          INSERT INTO finance.synthetic_delivery_budget_revisions(scope,revision,cap_minor)
           VALUES('local-delivery-subscription-v1',1,1000);""", database)

        def compete(expressions):
            gate = Barrier(len(expressions))

            def run(expression):
                gate.wait(timeout=15)
                return sql(f"""CREATE FUNCTION pg_temp.command() RETURNS text LANGUAGE plpgsql AS $$
                  BEGIN PERFORM {expression}; RETURN 'accepted';
                  EXCEPTION WHEN SQLSTATE 'BT015' OR SQLSTATE 'BT013' THEN RETURN 'conflict'; END $$;
                  SELECT pg_temp.command();""", database)

            with ThreadPoolExecutor(max_workers=len(expressions)) as pool:
                return list(pool.map(run, expressions))

        result = compete([f"finance.reserve_synthetic_delivery_funding({order},'YER',1,600)"
                          for order in (930111, 930112)])
        if sorted(result) != ["accepted", "conflict"]:
            raise AssertionError(f"Concurrent cap exceeded: {result}")
        if sql("SELECT count(*) FROM finance.synthetic_delivery_sponsorships;", database) != "1":
            raise AssertionError("Unexpected reservation count")
        sql("SELECT finance.release_synthetic_delivery_funding(order_id) FROM finance.synthetic_delivery_sponsorships;", database)
        order = sql("SELECT order_id FROM finance.synthetic_delivery_sponsorships;", database)
        other = 930112 if order == "930111" else 930111
        result = compete([f"finance.reserve_synthetic_delivery_funding({other},'YER',1,600)",
                          "finance.set_synthetic_delivery_budget('00000000-0000-4000-8000-000000930012',gen_random_uuid(),1,500)"])
        if sorted(result) != ["accepted", "conflict"]:
            raise AssertionError(f"Concurrent budget revision failed: {result}")
        print("PASS concurrent synthetic delivery funding and budget revisions")
    finally:
        sql(f"DROP DATABASE {database} WITH (FORCE);", "stores")
