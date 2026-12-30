"""Verify durable synthetic prize draws on independent PostgreSQL connections."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier


def verify(sql, template):
    database = "prize_wheel_race"
    sql(f"CREATE DATABASE {database} TEMPLATE {template};", "stores")
    try:
        sql("""INSERT INTO identity.people(id) SELECT n FROM generate_series(928001,928012) n;
          INSERT INTO identity.identity_links(provider_subject,person_id)
           SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,n
           FROM generate_series(928001,928012) n;
          INSERT INTO promotions.synthetic_wheel_campaigns
           (key,budget_points,first_threshold,second_threshold,middle_points,maximum_points)
           VALUES ('local-prize-wheel-v1',3000,7000,9500,100,300);""", database)

        def compete(people, roll):
            gate = Barrier(len(people))

            def draw(person):
                gate.wait(timeout=15)
                return sql(f"""CREATE FUNCTION pg_temp.draw() RETURNS text LANGUAGE plpgsql AS $$
                  BEGIN
                   PERFORM promotions.spin_synthetic_wheel(
                    ('00000000-0000-4000-8000-'||lpad('{person}',12,'0'))::uuid,{roll});
                   RETURN 'accepted';
                  EXCEPTION WHEN SQLSTATE 'BT012' THEN RETURN 'exhausted'; END $$;
                  SELECT pg_temp.draw();""", database)

            with ThreadPoolExecutor(max_workers=len(people)) as pool:
                return list(pool.map(draw, people))

        if compete([928001, 928001], 0) != ["accepted", "accepted"]:
            raise AssertionError("Concurrent replay failed")
        if sql("SELECT count(*) FROM promotions.synthetic_wheel_draws;", database) != "1":
            raise AssertionError("Duplicate draw")
        results = compete(list(range(928002, 928013)), 9999)
        if results.count("accepted") != 10 or results.count("exhausted") != 1:
            raise AssertionError(f"Concurrent budget exceeded: {results}")
        if sql("""SELECT count(*)=11 AND sum(points)=3000 AND count(entry_id)=10
          FROM promotions.synthetic_wheel_draws;""", database) != "t":
            raise AssertionError("Draw or credit evidence leaked")
        print("PASS concurrent synthetic wheel replay and budget")
    finally:
        sql(f"DROP DATABASE {database} WITH (FORCE);", "stores")
