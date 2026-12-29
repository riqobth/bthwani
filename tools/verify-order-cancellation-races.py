"""Run cancellation races against a clone of a pristine migrated database.

Called by verify-database.py with its docker-backed sql(statement, database)
helper. The clone is always dropped, including after a failed assertion.
"""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
from threading import Barrier
import time
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[1]
CUSTOMER = "'00000000-0000-4000-8000-000000902001'"
MERCHANT = "'00000000-0000-4000-8000-000000902002'"
OPERATOR = "'00000000-0000-4000-8000-000000902003'"
STOCK = "'00000000-0000-4000-8000-000000902006'"


def verify(sql, source_database):
    database = "cancellation_race_" + uuid4().hex
    sql(f"CREATE DATABASE {database} TEMPLATE {source_database};")
    try:
        def query(statement):
            return sql(statement, database)

        def race(statements):
            gate = Barrier(len(statements))

            def execute(statement):
                gate.wait(timeout=15)
                return query("SET ROLE scope_runtime; SET statement_timeout='15s'; " + statement)

            with ThreadPoolExecutor(max_workers=len(statements)) as pool:
                return list(pool.map(execute, statements))

        def require(condition, message):
            if not condition:
                raise RuntimeError("Cancellation race: " + message)

        def wait_for_session(name, event_type, event=None):
            deadline = time.monotonic() + 8
            event_filter = f" AND wait_event='{event}'" if event else ""
            while query(f"""SELECT EXISTS(SELECT FROM pg_stat_activity
                WHERE datname=current_database() AND application_name='{name}'
                AND wait_event_type='{event_type}'{event_filter});""") != "t":
                if time.monotonic() >= deadline:
                    raise RuntimeError(f"Cancellation race: {name} did not wait on {event or event_type}")
                time.sleep(0.02)

        # Pause the first command inside a test-only trigger after it has taken
        # its production locks. Start the second command and observe its lock
        # wait before releasing the first. This exercises the lock order even
        # on a fast machine where a simultaneous start rarely overlaps.
        query("""
          CREATE TABLE public.cancellation_race_gate_release(id bigint PRIMARY KEY);
          CREATE FUNCTION public.cancellation_race_gate() RETURNS trigger
            LANGUAGE plpgsql AS $$
          BEGIN
            PERFORM pg_advisory_xact_lock(TG_ARGV[0]::bigint);
            RETURN NEW;
          END $$;
        """)

        def gated_race(first, second, gate_key):
            name = "cancel-race-" + uuid4().hex
            with ThreadPoolExecutor(max_workers=3) as pool:
                gate = pool.submit(query, f"""
                  SET application_name='{name}-gate'; SET statement_timeout='30s';
                  SELECT pg_advisory_lock({gate_key});
                  DO $$ BEGIN
                    WHILE NOT EXISTS(SELECT FROM public.cancellation_race_gate_release WHERE id={gate_key})
                    LOOP PERFORM pg_sleep(0.02); END LOOP;
                  END $$;
                """)
                try:
                    wait_for_session(name + "-gate", "Timeout", "PgSleep")
                    def execute(suffix, statement):
                        return query(f"SET application_name='{name}-{suffix}'; "
                                     "SET ROLE scope_runtime; SET statement_timeout='15s'; " + statement)
                    one = pool.submit(execute, "first", first)
                    wait_for_session(name + "-first", "Lock", "advisory")
                    two = pool.submit(execute, "second", second)
                    wait_for_session(name + "-second", "Lock")
                finally:
                    query(f"INSERT INTO public.cancellation_race_gate_release VALUES({gate_key});")
                gate.result()
                return one.result(), two.result()

        fixture = (ROOT / "backend/internal/modules/commerce/testdata/checkout_saleable_verify.sql").read_text()
        query(fixture.split("\nBEGIN;", 1)[0])
        query(f"""
          INSERT INTO identity.identity_links(provider_subject,person_id)
            VALUES ({MERCHANT},902002);
          INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
          INSERT INTO operators.operators(id,person_id,state) VALUES(902003,902003,'active');
          UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2
            WHERE root_stock_id={STOCK};
        """)

        def publish(key, expected, ready):
            return (f"SELECT commerce.publish_cancellation_policy({OPERATOR},'{key}',"
                    f"{expected},true,true,{str(ready).lower()},true);")

        key = uuid4()
        publications = [json.loads(v) for v in race([publish(key, 0, True)] * 4)]
        require(all(p == publications[0] for p in publications), "publication replay differed")
        version = publications[0]["version"]
        results = [json.loads(v) for v in race([publish(uuid4(), version, True),
                                               publish(uuid4(), version, False)])]
        require(sum(isinstance(v, dict) for v in results) == 1 and 409 in results,
                f"policy compare-and-swap did not select one winner: {results}")

        def checkout():
            order = int(query(f"""SELECT commerce.create_order_with_tender({CUSTOMER},902002,'{uuid4()}',
              ARRAY[902002::bigint],ARRAY[2],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);"""))
            require(order > 0, f"checkout failed: {order}")
            return order

        duplicate, contested, rejected = checkout(), checkout(), checkout()
        account = int(query(f"SELECT finance.ensure_account('customer',902001,'available','USD');"))
        query(f"UPDATE finance.accounts SET balance_minor=1000 WHERE id={account};")
        for order in (duplicate, contested):
            hold = int(query(f"SELECT finance.hold_order_payment_fenced({CUSTOMER},{order},'{uuid4()}',1,100,'USD');"))
            require(hold > 0, f"hold failed for {order}")

        def stock():
            return int(query(f"SELECT available_qty FROM inventory.stock WHERE id={STOCK};"))

        def coupons():
            return int(query("SELECT redeemed_count FROM promotions.coupons WHERE id=902002;"))

        def balance():
            return int(query(f"SELECT balance_minor FROM finance.accounts WHERE id={account};"))

        def check_order(order, status, decisions, releases, redeemed):
            actual = query(f"""SELECT o.status || '|' ||
              (SELECT count(*) FROM commerce.order_cancellation_decisions WHERE order_id=o.id) || '|' ||
              (SELECT count(*) FROM finance.journal_entries WHERE reference_id=o.id AND reference_type='order_release') || '|' ||
              (SELECT count(*) FROM promotions.order_redemptions WHERE order_id=o.id AND released_at IS NULL)
              FROM commerce.orders o WHERE o.id={order};""")
            require(actual == f"{status}|{decisions}|{releases}|{redeemed}",
                    f"unexpected durable state for {order}: {actual}")

        baseline_stock, baseline_coupons, baseline_balance = stock(), coupons(), balance()
        cancel = f"SELECT commerce.cancel_customer_order({CUSTOMER},{duplicate},1);"
        require(race([cancel] * 4) == ["2"] * 4, "duplicate customer cancellation failed")
        check_order(duplicate, "cancelled", 1, 1, 0)
        require((stock(), coupons(), balance()) == (baseline_stock + 2, baseline_coupons - 1, baseline_balance + 100),
                "duplicate cancellation changed stock, coupon or money more than once")
        require(query(f"SET ROLE scope_runtime; SELECT commerce.cancel_customer_order({MERCHANT},{duplicate},1);") == "0",
                "another actor replayed cancellation")

        baseline_stock, baseline_coupons, baseline_balance = stock(), coupons(), balance()
        cancel = f"SELECT commerce.cancel_customer_order({CUSTOMER},{contested},1);"
        accept = f"SELECT commerce.transition_store_order({MERCHANT},902002,{contested},1,'accept');"
        results = race([cancel, accept])
        require(sorted(results) == ["-1", "2"], f"cancel/accept did not select one winner: {results}")
        if results[0] == "2":
            check_order(contested, "cancelled", 1, 1, 0)
            expected = baseline_stock + 2, baseline_coupons - 1, baseline_balance + 100
        else:
            check_order(contested, "accepted", 0, 0, 1)
            expected = baseline_stock, baseline_coupons, baseline_balance
        require((stock(), coupons(), balance()) == expected, "cancel/accept leaked resources")

        baseline_stock, baseline_coupons, baseline_balance = stock(), coupons(), balance()
        reject = f"SELECT commerce.transition_store_order({MERCHANT},902002,{rejected},1,'reject');"
        require(race([reject] * 4) == ["2"] * 4, "duplicate merchant rejection failed")
        check_order(rejected, "rejected", 1, 0, 0)
        require((stock(), coupons(), balance()) == (baseline_stock + 2, baseline_coupons - 1, baseline_balance),
                "merchant rejection duplicated resource changes")

        def checkout_command(subject, request):
            return (f"SELECT commerce.create_order_with_tender({subject},902002,'{request}',"
                    "ARRAY[902002::bigint],ARRAY[2],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,"
                    "'FREE','wallet',false);")

        # Checkout locks the customer before reading the existing order. A
        # cancellation must retain a compatible person lock before the order
        # lock, including when it later inserts the actor's foreign key.
        request = uuid4()
        order = int(query("SET ROLE scope_runtime; " + checkout_command(CUSTOMER, request)))
        require(order > 0, f"replay fixture checkout failed: {order}")
        hold = int(query(f"SELECT finance.hold_order_payment_fenced({CUSTOMER},{order},'{uuid4()}',1,100,'USD');"))
        require(hold > 0, "replay fixture hold failed")
        baseline_stock, baseline_coupons, baseline_balance = stock(), coupons(), balance()
        query(f"""CREATE TRIGGER cancellation_race_pause BEFORE UPDATE OF status ON commerce.orders
          FOR EACH ROW WHEN (NEW.id={order} AND NEW.status='cancelled')
          EXECUTE FUNCTION public.cancellation_race_gate('867530901');""")
        cancelled, replayed = gated_race(
            f"SELECT commerce.cancel_customer_order({CUSTOMER},{order},1);",
            checkout_command(CUSTOMER, request), 867530901)
        require((cancelled, replayed) == ("2", str(order)),
                f"cancel/checkout replay failed: {cancelled}, {replayed}")
        check_order(order, "cancelled", 1, 1, 0)
        require((stock(), coupons(), balance()) == (baseline_stock + 2, baseline_coupons - 1, baseline_balance + 100),
                "cancel/checkout replay changed resources more than once")
        query("DROP TRIGGER cancellation_race_pause ON commerce.orders;")

        # A publisher may also place an order as a customer. Publication
        # records that person after locking the policy head, while checkout
        # captures the head after locking the person.
        version = int(query("SELECT version FROM commerce.order_cancellation_policy_head WHERE singleton;"))
        request = uuid4()
        query(f"""CREATE TRIGGER cancellation_race_pause BEFORE INSERT ON commerce.order_cancellation_policies
          FOR EACH ROW WHEN (NEW.request_id='{request}'::uuid)
          EXECUTE FUNCTION public.cancellation_race_gate('867530902');""")
        publication, checkout_result = gated_race(
            publish(request, version, True), checkout_command(OPERATOR, uuid4()), 867530902)
        published = json.loads(publication)
        require(isinstance(published, dict) and published["version"] == version + 1,
                f"publication failed: {publication}")
        order = int(checkout_result)
        require(order > 0, f"operator checkout failed: {checkout_result}")
        snapshot = query(f"""SELECT s.policy_version || '|' || o.customer_person_id
          FROM commerce.order_cancellation_snapshots s JOIN commerce.orders o ON o.id=s.order_id
          WHERE o.id={order};""")
        require(snapshot == f"{version + 1}|902003", f"checkout captured unexpected policy or actor: {snapshot}")
        query("DROP TRIGGER cancellation_race_pause ON commerce.order_cancellation_policies;")
    finally:
        sql(f"DROP DATABASE {database};")
