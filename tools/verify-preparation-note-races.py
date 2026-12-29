"""Verify checkout holds the offer permission through commit in a disposable clone."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]


def verify(sql, database):
    clone = "food_note_race"
    sql(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        def query(statement):
            return sql(statement, clone)

        checkout = (ROOT / "backend/internal/modules/commerce/testdata/checkout_saleable_verify.sql").read_text()
        query(checkout.split("\nBEGIN;", 1)[0])
        merchant = "'00000000-0000-4000-8000-000000902002'"
        customer = "'00000000-0000-4000-8000-000000902001'"
        key = "'00000000-0000-4000-8000-000000902099'"
        query(f"INSERT INTO identity.identity_links(provider_subject,person_id) VALUES({merchant},902002); "
              "INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);")
        version = json.loads(query(f"SELECT catalog.owner_offer_preparation_note({merchant},902002,902002);"))["identityVersion"]
        query(f"SELECT catalog.save_offer_preparation_note({merchant},902002,902002,gen_random_uuid(),0,'{version}',true);")
        query("CREATE TABLE public.food_note_race_gate (released boolean NOT NULL); "
              "INSERT INTO public.food_note_race_gate VALUES (false);")
        review = (f"jsonb_build_object('requestId',{key}::text,'storeId',902002,'items',"
                  f"jsonb_build_array(jsonb_build_object('itemId',902002,'preparationNote',"
                  f"jsonb_build_object('text','بدون ملح','identityVersion','{version}'))))")
        assert query(f"SELECT commerce.save_checkout_attempt({customer},{key},{review});") == "1"
        holder_sql = f"""SET application_name='food-note-checkout'; BEGIN;
        DO $$ DECLARE o bigint; BEGIN
        o:=commerce.create_order_on_stock_typed({customer},902002,{key},ARRAY[902002::bigint],ARRAY[1],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
        IF o<=0 OR commerce.bind_order_preparation_notes({customer},o,{key},{review})<>1
        THEN RAISE EXCEPTION 'binding failed %',o; END IF;
        END $$;
        DO $gate$ DECLARE deadline timestamptz:=clock_timestamp()+interval '30 seconds'; BEGIN
          WHILE NOT (SELECT released FROM public.food_note_race_gate) LOOP
            IF clock_timestamp()>deadline THEN RAISE EXCEPTION 'Race gate timed out'; END IF;
            PERFORM pg_sleep(0.02);
          END LOOP;
        END $gate$; COMMIT;"""

        def wait_for(statement, future, message):
            end = time.monotonic() + 10
            while query(statement) != "t":
                if future.done():
                    future.result()
                    raise RuntimeError(message)
                if time.monotonic() >= end:
                    raise RuntimeError(message)
                time.sleep(0.02)

        with ThreadPoolExecutor(max_workers=2) as pool:
            holder = pool.submit(query, holder_sql)
            try:
                wait_for("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='food-note-checkout' "
                         "AND wait_event='PgSleep');", holder, "Checkout did not bind")
                writer = pool.submit(query, f"SET application_name='food-note-writer'; SET ROLE scope_runtime; "
                                     f"SELECT catalog.save_offer_preparation_note({merchant},902002,902002,"
                                     f"gen_random_uuid(),1,'{version}',false);")
                wait_for("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='food-note-writer' "
                         "AND wait_event_type='Lock' AND wait_event='advisory');", writer, "Writer did not wait")
            finally:
                query("UPDATE public.food_note_race_gate SET released=true;")
            holder.result()
            result = json.loads(writer.result())
            assert result["revision"] == 2 and not result["enabled"], result
        assert query(f"SELECT commerce.bind_order_preparation_notes({customer},id,{key},{review}) "
                     f"FROM commerce.orders WHERE request_id={key};") == "1"
        assert query("SELECT count(*) FROM commerce.order_preparation_notes "
                     "WHERE bound AND notes->'902002'->>'text'='بدون ملح';") == "1"
    finally:
        sql(f"DROP DATABASE {clone};", database)
