"""Verify gift funding against concurrent identity retirement and cancellation."""
from concurrent.futures import ThreadPoolExecutor
import json
import time
from uuid import uuid4


def verify(sql, source_database):
    database = "gift_recipient_" + uuid4().hex
    sql(f"CREATE DATABASE {database} TEMPLATE {source_database};")
    try:
        def query(statement):
            return sql(statement, database)

        payer = "'00000000-0000-4000-8000-000000938041'"
        recipient = "'00000000-0000-4000-8000-000000938042'"
        query(f"""
          BEGIN; SET LOCAL session_replication_role=replica;
          INSERT INTO identity.people(id) VALUES (938041),(938042);
          INSERT INTO identity.identity_links(provider_subject,person_id)
            VALUES ({payer},938041),({recipient},938042);
          INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor)
            VALUES (9380410,'customer',938041,'available','YER',10000);
          COMMIT;
        """)

        def pending(key):
            result = json.loads(query(f"SET ROLE scope_runtime; SELECT finance.issue_gift_credit("
                                      f"{payer},'{key}',938042,false,1000,0,'YER',NULL);"))
            if result["state"] != "pending_recipient_verification":
                raise RuntimeError("Gift did not remain pending")
            return result["id"]

        def wait_for(name, event_type, future):
            deadline = time.monotonic() + 10
            while query(f"SELECT EXISTS(SELECT FROM pg_stat_activity WHERE datname=current_database() "
                        f"AND application_name='{name}' AND wait_event_type='{event_type}');") != "t":
                if future.done():
                    future.result()
                    raise RuntimeError("Gift race did not reach expected wait")
                if time.monotonic() >= deadline:
                    raise RuntimeError("Gift race timed out")
                time.sleep(0.02)

        def race(first, second, after_wait=""):
            name = "gift-" + uuid4().hex
            with ThreadPoolExecutor(max_workers=2) as pool:
                one = pool.submit(query, f"SET application_name='{name}-first'; SET statement_timeout='15s'; "
                                  f"BEGIN; {first} SELECT pg_sleep(3); {after_wait} COMMIT;")
                wait_for(name + "-first", "Timeout", one)
                two = pool.submit(query, f"SET application_name='{name}-second'; SET statement_timeout='15s'; "
                                  f"SET ROLE scope_runtime; {second}")
                wait_for(name + "-second", "Lock", two)
                one.result()
                return two.result().splitlines()[-1]

        gift = pending(uuid4())
        result = race(f"DELETE FROM identity.identity_links WHERE provider_subject={recipient};",
                      f"SELECT finance.verify_gift_credit_recipient({payer},{gift},'{uuid4()}',938042);")
        if result != "409" or query("SELECT balance_minor FROM finance.accounts WHERE id=9380410;") != "10000":
            raise RuntimeError("Retired recipient caused a debit")
        if query(f"SELECT count(*) FROM finance.journal_entries WHERE reference_type='gift_credit_issue' "
                 f"AND reference_id={gift};") != "0":
            raise RuntimeError("Rejected activation created a journal entry")

        # A different registered recipient allows cancellation to win the row lock.
        query(f"INSERT INTO identity.people(id) VALUES (938043); "
              f"INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ('{uuid4()}',938043);")
        doc = json.loads(query(f"SET ROLE scope_runtime; SELECT finance.issue_gift_credit("
                               f"{payer},'{uuid4()}',938043,false,1000,0,'YER',NULL);"))
        gift = doc["id"]
        result = race(f"SELECT id FROM finance.gift_credits WHERE id={gift} FOR UPDATE;",
                      f"SELECT finance.verify_gift_credit_recipient({payer},{gift},'{uuid4()}',938043);",
                      f"SELECT finance.cancel_gift_credit({payer},{gift},'{uuid4()}',NULL);")
        if result != "409" or query("SELECT balance_minor FROM finance.accounts WHERE id=9380410;") != "10000":
            raise RuntimeError("Cancelled gift caused a debit")
        if query(f"SELECT state FROM finance.gift_credits WHERE id={gift};") != "cancelled":
            raise RuntimeError("Cancellation did not win the gift lock")
        print("PASS gift recipient retirement and concurrent cancellation")
    finally:
        sql(f"DROP DATABASE {database};")
