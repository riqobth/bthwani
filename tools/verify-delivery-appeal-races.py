"""Verify delivery appeal capture serializes with a Customer rating edit."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import time


def verify(sql, template):
    database = "delivery_appeal_race"
    fixture = (Path(__file__).resolve().parents[1] /
               "backend/internal/modules/support/testdata/recorded_delivery_rating_appeal_verify.sql").read_text()
    setup = fixture.split(" IF support.submit_captain_appeal(", 1)[0]
    sql(f"CREATE DATABASE {database} TEMPLATE {template};", "stores")
    try:
        def query(statement):
            return sql(statement, database)

        query(setup + "END $$; COMMIT;")
        captain = "'00000000-0000-4000-8000-000000919102'"
        customer = "'00000000-0000-4000-8000-000000919101'"
        request = "'10000000-0000-4000-8000-000000919101'"
        appeal = (f"support.submit_captain_appeal({captain},{request},'rating','delivery-rating:919111',"
                  "'تقييم التوصيل #919111: 4/5','سبب الاعتراض')")
        with ThreadPoolExecutor(max_workers=1) as pool:
            holder = pool.submit(query, f"BEGIN; SET application_name='delivery-appeal-holder'; "
                                 f"SELECT {appeal}->>'id'; SELECT pg_sleep(2); COMMIT;")
            deadline = time.monotonic() + 10
            while query("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE "
                        "application_name='delivery-appeal-holder' AND wait_event='PgSleep');") != "t":
                if holder.done() or time.monotonic() >= deadline:
                    raise AssertionError("Appeal did not hold the rating lock")
                time.sleep(0.03)
            blocked = query(f"""SET lock_timeout='200ms';
              CREATE FUNCTION pg_temp.edit_rating() RETURNS text LANGUAGE plpgsql AS $$
              BEGIN
               PERFORM discovery.order_delivery_rating({customer},919111,5,1);
               RETURN 'unblocked';
              EXCEPTION WHEN lock_not_available THEN RETURN 'blocked'; END $$;
              SELECT pg_temp.edit_rating();""")
            if blocked != "blocked":
                raise AssertionError("Rating edit did not wait for appeal capture")
            holder.result()
        if query(f"SELECT discovery.order_delivery_rating({customer},919111,5,1)->>'score';") != "5":
            raise AssertionError("Rating edit failed after appeal committed")
        if query(f"SELECT {appeal}->>'originalDecision';") != "تقييم التوصيل #919111: 4/5":
            raise AssertionError("Replay lost the captured rating")
        print("PASS delivery appeal and rating edit serialization, original replay")
    finally:
        sql(f"DROP DATABASE {database} WITH (FORCE);", "stores")
