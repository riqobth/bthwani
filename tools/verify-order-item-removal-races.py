"""Exercise concurrent item proposals and consent against a disposable database clone."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
from threading import Barrier
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[1]
CUSTOMER = "'00000000-0000-4000-8000-000000902001'"
MERCHANT = "'00000000-0000-4000-8000-000000902002'"


def verify(sql, source_database):
    database = "item_removal_race_" + uuid4().hex
    sql(f"CREATE DATABASE {database} TEMPLATE {source_database};")
    try:
        def query(statement):
            return sql(statement, database)

        def require(condition, message):
            if not condition:
                raise RuntimeError("Item removal race: " + message)

        def race(statements):
            gate = Barrier(len(statements))

            def execute(statement):
                gate.wait(timeout=15)
                return query("SET ROLE scope_runtime; SET statement_timeout='15s'; " + statement)

            with ThreadPoolExecutor(max_workers=len(statements)) as pool:
                return list(pool.map(execute, statements))

        checkout = (ROOT / "backend/internal/modules/commerce/testdata/checkout_saleable_verify.sql").read_text()
        setup = (ROOT / "backend/internal/modules/commerce/testdata/order_item_removal_verify.sql").read_text()
        query(checkout.split("\nBEGIN;", 1)[0])
        query(setup.split("DO $test$", 1)[0] + "\nCOMMIT;")
        account = int(query("SELECT finance.ensure_account('customer',902001,'available','USD');"))
        query(f"UPDATE finance.accounts SET balance_minor=5000 WHERE id={account};")

        def create():
            order = int(query(f"""SELECT commerce.create_order_with_tender({CUSTOMER},902002,'{uuid4()}',
              ARRAY[902002::bigint,902024::bigint],ARRAY[2,1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,
              'FREE','wallet',false);"""))
            require(order > 0, "checkout failed")
            held = int(query(f"SELECT finance.hold_order_payment_fenced({CUSTOMER},{order},'{uuid4()}',1,300,'USD');"))
            require(held > 0, "hold failed")
            require(query(f"SELECT commerce.transition_store_order({MERCHANT},902002,{order},1,'accept');") == "2",
                    "acceptance failed")
            return order

        order = create()

        def propose(key):
            return (f"SELECT commerce.propose_order_item_removal({MERCHANT},902002,{order},2,"
                    f"'{key}',ARRAY[902024::bigint],'Unavailable');")

        results = [json.loads(value) for value in race([propose(uuid4()), propose(uuid4())])]
        winners = [value for value in results if isinstance(value, dict)]
        if not (len(winners) == 1 and 409 in results and winners[0]["state"] == "pending"):
            diagnostic = query(f"""SELECT jsonb_build_object('order',(SELECT to_jsonb(o) FROM commerce.orders o WHERE id={order}),
              'plan',inventory.order_item_removal_plan({order},ARRAY[902024::bigint]),
              'quote',finance.quote_order_item_removal({order},ARRAY[902024::bigint]),
              'actor',commerce.order_item_removal_actor({MERCHANT},{order},902002));""")
            raise RuntimeError(f"Item removal race: competing proposals {results}; {diagnostic}")
        proposal = winners[0]["proposalId"]
        request = uuid4()

        def decide(key, accept):
            return (f"SELECT commerce.decide_order_item_removal({CUSTOMER},{order},'{proposal}',2,"
                    f"'{key}',{str(accept).lower()});")

        before = int(query(f"SELECT balance_minor FROM finance.accounts WHERE id={account};"))
        results = [json.loads(value) for value in race([decide(request, True)] * 4)]
        require(all(value == results[0] for value in results) and results[0]["state"] == "accepted",
                f"duplicate consent: {results}")
        require(json.loads(query(decide(uuid4(), False))) == 409, "conflicting consent was accepted")
        actual = query(f"""SELECT
          (SELECT count(*) FROM commerce.order_item_removal_decisions d
            JOIN commerce.order_item_removal_proposals p ON p.id=d.proposal_id WHERE p.order_id={order}) || '|' ||
          (SELECT count(*) FROM finance.order_item_adjustments WHERE order_id={order}) || '|' ||
          (SELECT count(*) FROM inventory.order_item_removal_adjustments WHERE order_id={order}) || '|' ||
          (SELECT balance_minor FROM finance.accounts WHERE id={account});""")
        require(actual == f"1|1|1|{before + 200}", f"duplicate effects: {actual}")
    finally:
        sql(f"DROP DATABASE {database} WITH (FORCE);")
