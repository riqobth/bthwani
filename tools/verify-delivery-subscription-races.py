"""Exercise synthetic delivery commands with independent PostgreSQL connections."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier


def verify(sql, template):
    database = "delivery_subscription_race"
    sql(f"CREATE DATABASE {database} TEMPLATE {template};", "stores")
    try:
        sql("""SET session_replication_role=replica;
          INSERT INTO identity.people(id) VALUES(929101),(929102);
          INSERT INTO identity.identity_links(provider_subject,person_id)
           VALUES('00000000-0000-4000-8000-000000929101',929101),('00000000-0000-4000-8000-000000929102',929102);
          INSERT INTO operators.operators(id,person_id,state) VALUES(929102,929102,'active');
          INSERT INTO merchants.stores(id,name) VALUES(929101,'Race Store');
          INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at,marketplace_consent)
           VALUES(929101,gen_random_uuid(),'Race Store','City','Address','published',clock_timestamp(),true);
          SET session_replication_role=origin;
          INSERT INTO promotions.synthetic_delivery_plan_versions
           (plan_key,revision,label,price,deliveries,days,minimum,fee,cost,published)
           VALUES('basic',1,'Basic',1200,4,30,0,400,250,true);
          INSERT INTO promotions.synthetic_delivery_plan_stores VALUES('basic',1,929101);""", database)

        def compete(expressions):
            gate = Barrier(len(expressions))

            def run(expression):
                gate.wait(timeout=15)
                return sql(f"""CREATE FUNCTION pg_temp.command() RETURNS text LANGUAGE plpgsql AS $$
                  BEGIN PERFORM {expression}; RETURN 'accepted';
                  EXCEPTION WHEN SQLSTATE 'BT014' THEN RETURN 'conflict'; END $$;
                  SELECT pg_temp.command();""", database)

            with ThreadPoolExecutor(max_workers=len(expressions)) as pool:
                return list(pool.map(run, expressions))

        customer = "'00000000-0000-4000-8000-000000929101'"
        operator = "'00000000-0000-4000-8000-000000929102'"
        payload = """'{"planId":"basic","revision":1,"consent":true}'::jsonb"""
        same = f"promotions.write_synthetic_delivery({customer},'00000000-0000-4000-8000-000000000098','subscribe',{payload})"
        if compete([same] * 6) != ["accepted"] * 6:
            raise AssertionError("Concurrent replay failed")
        if sql("SELECT count(*) FROM promotions.synthetic_delivery_subscriptions;", database) != "1":
            raise AssertionError("Duplicate subscription created")
        another = f"promotions.write_synthetic_delivery({customer},gen_random_uuid(),'subscribe',{payload})"
        if compete([another] * 4) != ["conflict"] * 4:
            raise AssertionError("Concurrent active subscriptions accepted")
        plan = """'{"planId":"basic","revision":1,"price":1500,"deliveries":5,"days":30,
          "minimum":100,"fee":400,"cost":250,"storeIds":["929101"],"published":true}'::jsonb"""
        edit = f"promotions.write_synthetic_delivery({operator},gen_random_uuid(),'plan',{plan})"
        result = compete([edit] * 6)
        if result.count("accepted") != 1 or result.count("conflict") != 5:
            raise AssertionError(f"Concurrent plan revisions: {result}")
        if sql(f"SELECT promotions.read_synthetic_delivery_subscription({customer})->'plan'->>'price';", database) != "1200":
            raise AssertionError("Historical terms changed")
        print("PASS concurrent synthetic delivery commands and plan revisions")
    finally:
        sql(f"DROP DATABASE {database} WITH (FORCE);", "stores")
