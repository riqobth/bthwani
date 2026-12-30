"""Verify durable synthetic prize draws on independent PostgreSQL connections."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from time import monotonic, sleep


def verify(sql, template):
    database = "prize_wheel_race"
    sql(f"CREATE DATABASE {database} TEMPLATE {template};", "stores")
    try:
        sql("""INSERT INTO identity.people(id) SELECT n FROM generate_series(928001,928013) n;
          INSERT INTO identity.identity_links(provider_subject,person_id)
           SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,n
           FROM generate_series(928001,928013) n;
          INSERT INTO operators.operators(id,person_id,state) VALUES(928013,928013,'active');
          INSERT INTO promotions.synthetic_wheel_campaigns
           (key,budget_points,first_threshold,second_threshold,middle_points,maximum_points)
           VALUES ('local-prize-wheel-v1',3000,7000,9500,100,300);""", database)

        operator = "'00000000-0000-4000-8000-000000928013'"
        customer = "'00000000-0000-4000-8000-000000928001'"

        def command(expression):
            return f"""CREATE FUNCTION pg_temp.command() RETURNS text LANGUAGE plpgsql AS $$
              BEGIN PERFORM {expression}; RETURN 'accepted';
              EXCEPTION WHEN SQLSTATE 'BT012' OR SQLSTATE 'BT013' OR feature_not_supported
              THEN RETURN 'conflict'; END $$; SELECT pg_temp.command();"""

        def ordered(first, second):
            def holder():
                return sql(f"""SET application_name='wheel-budget-holder'; BEGIN;
                  DO $$ BEGIN PERFORM {first}; END $$; SELECT pg_sleep(2); COMMIT;""", database)

            with ThreadPoolExecutor(max_workers=2) as pool:
                holding = pool.submit(holder)
                deadline = monotonic() + 15
                while sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='wheel-budget-holder' AND wait_event='PgSleep');", database) != "t":
                    if holding.done():
                        holding.result()
                        raise AssertionError("Holder finished before coordination")
                    if monotonic() > deadline:
                        raise AssertionError("Holder did not acquire campaign lock")
                    sleep(0.05)
                competing = pool.submit(sql, command(second), database)
                holding.result()
                return competing.result()

        edit = lambda rev, cap: f"promotions.set_synthetic_wheel_budget({operator},gen_random_uuid(),{rev},{cap})"
        if ordered(edit(0, 1), f"promotions.spin_synthetic_wheel({customer},7000)") != "conflict":
            raise AssertionError("Draw ignored a committed budget reduction")
        if sql(command(edit(1, 3000)), database) != "accepted":
            raise AssertionError("Budget restore failed")
        if ordered(f"promotions.spin_synthetic_wheel('00000000-0000-4000-8000-000000928013',7000)", edit(2, 1)) != "conflict":
            raise AssertionError("Budget ignored committed award")
        if ordered(edit(2, 3001), edit(2, 3002)) != "conflict":
            raise AssertionError("Competing budget revisions both succeeded")
        if sql(command(edit(3, 3100)), database) != "accepted":
            raise AssertionError("Final budget setup failed")
        if sql("BEGIN ISOLATION LEVEL REPEATABLE READ; " + command(edit(4, 3200)) + " ROLLBACK;", database) != "conflict":
            raise AssertionError("Unsafe isolation accepted")
        request = "gen_random_uuid()"
        gate = Barrier(2)
        def replay(_):
            gate.wait(timeout=15)
            return sql(command(f"promotions.set_synthetic_wheel_budget({operator},'00000000-0000-4000-8000-000000000099',4,3101)"), database)
        with ThreadPoolExecutor(max_workers=2) as pool:
            if list(pool.map(replay, range(2))) != ["accepted", "accepted"]:
                raise AssertionError("Concurrent budget replay failed")
        if sql("SELECT max(revision) FROM promotions.synthetic_wheel_budget_revisions;", database) != "5":
            raise AssertionError("Budget replay duplicated a revision")
        if sql(command(edit(5, 3100)), database) != "accepted":
            raise AssertionError("Budget setup failed")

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
        if sql("SELECT count(*) FROM promotions.synthetic_wheel_draws;", database) != "2":
            raise AssertionError("Duplicate draw")
        results = compete(list(range(928002, 928013)), 9999)
        if results.count("accepted") != 10 or results.count("exhausted") != 1:
            raise AssertionError(f"Concurrent budget exceeded: {results}")
        if sql("""SELECT count(*)=12 AND sum(points)=3100 AND count(entry_id)=11
          FROM promotions.synthetic_wheel_draws;""", database) != "t":
            raise AssertionError("Draw or credit evidence leaked")
        print("PASS concurrent synthetic wheel replay and budget")
    finally:
        sql(f"DROP DATABASE {database} WITH (FORCE);", "stores")
