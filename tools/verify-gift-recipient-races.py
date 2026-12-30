"""Verify gift funding against concurrent identity retirement, cancellation and confirmation."""
from concurrent.futures import ThreadPoolExecutor
import json
import time
from uuid import uuid4


def verify_upgrade(sql, migrate):
    payer = "'00000000-0000-4000-8000-000000938051'"
    recipient = "'00000000-0000-4000-8000-000000938052'"
    sql(f"""
      INSERT INTO identity.people(id) VALUES (938051),(938052);
      INSERT INTO identity.identity_links(provider_subject,person_id)
        VALUES ({payer},938051),({recipient},938052);
      INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor)
        VALUES (9380510,'customer',938051,'available','XGC',10000);
    """)
    pending_key, confirmed_key, confirmation_key = uuid4(), uuid4(), uuid4()
    pending_old = f"finance.issue_gift_credit({payer},'{pending_key}',938052,false,1000,0,'XGC',NULL)"
    confirmed_old = f"finance.issue_gift_credit({payer},'{confirmed_key}',NULL,false,1000,0,'XGC',NULL)"
    pending = json.loads(sql(f"SET ROLE scope_runtime; SELECT {pending_old};"))
    confirmed_id = json.loads(sql(f"SET ROLE scope_runtime; SELECT {confirmed_old};"))["id"]
    confirmation = f"finance.verify_gift_credit_recipient({payer},{confirmed_id},'{confirmation_key}',938052)"
    confirmed = json.loads(sql(f"SET ROLE scope_runtime; SELECT {confirmation};"))
    if confirmed["state"] != "active":
        raise RuntimeError("Pre-upgrade fixture was not funded by its payer")

    migrate()

    pending_replay = f"finance.issue_gift_credit({payer},'{pending_key}',938052,1000,0,'XGC',NULL)"
    replay = json.loads(sql(f"SET ROLE scope_runtime; SELECT {pending_replay};"))
    if {k: v for k, v in replay.items() if k != "invitationClaimed"} != pending:
        raise RuntimeError("Upgrade changed the known pending issuance intent")
    for person in ("NULL", 938052):
        result = sql(f"SET ROLE scope_runtime; SELECT finance.issue_gift_credit("
                       f"{payer},'{confirmed_key}',{person},1000,0,'XGC',NULL);")
        if result != "503":
            raise RuntimeError("Upgrade inferred an unknown historical issuance intent")
    readback = sql(f"SET ROLE scope_runtime; SELECT finance.read_gift_credit({payer},{confirmed_id}) - 'events';")
    if {k: v for k, v in json.loads(readback).items() if k != "invitationClaimed"} != confirmed:
        raise RuntimeError("Upgrade changed the confirmed gift readback")
    if sql("SELECT balance_minor FROM finance.accounts WHERE id=9380510;") != "9000":
        raise RuntimeError("Upgrade changed the posted gift debit")
    sql("SELECT finance.assert_gift_credit_ledger_continuity();")
    print("PASS gift upgrade preserves pending intent and confirmed history without inferring original intent")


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

        def pending(person_id):
            result = json.loads(query(f"SET ROLE scope_runtime; SELECT finance.issue_gift_credit("
                                      f"{payer},'{uuid4()}',{person_id},1000,0,'YER',NULL);"))
            if result["state"] != "pending_recipient_verification" or result["payerDebited"]:
                raise RuntimeError("Gift did not remain pending")
            digest = uuid4().hex + uuid4().hex
            subject = query(f"SELECT provider_subject FROM identity.identity_links WHERE person_id={person_id};")
            query(f"SELECT finance.issue_gift_credit_invitation({payer},{result['id']},'{uuid4()}','{digest}'); "
                  f"SELECT finance.claim_gift_credit_invitation('{subject}','{digest}');")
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

        gift = pending(938042)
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
        gift = pending(938043)
        result = race(f"SELECT id FROM finance.gift_credits WHERE id={gift} FOR UPDATE;",
                      f"SELECT finance.verify_gift_credit_recipient({payer},{gift},'{uuid4()}',938043);",
                      f"SELECT finance.cancel_gift_credit({payer},{gift},'{uuid4()}',NULL);")
        if result != "409" or query("SELECT balance_minor FROM finance.accounts WHERE id=9380410;") != "10000":
            raise RuntimeError("Cancelled gift caused a debit")
        if query(f"SELECT state FROM finance.gift_credits WHERE id={gift};") != "cancelled":
            raise RuntimeError("Cancellation did not win the gift lock")

        gift = pending(938043)
        key = uuid4()
        confirmation = f"SELECT finance.verify_gift_credit_recipient({payer},{gift},'{key}',938043);"
        result = race(f"SET LOCAL ROLE scope_runtime; {confirmation}", confirmation)
        if json.loads(result)["state"] != "active":
            raise RuntimeError("Concurrent confirmation did not recover the active gift")
        if query("SELECT balance_minor FROM finance.accounts WHERE id=9380410;") != "9000":
            raise RuntimeError("Concurrent confirmation did not debit the payer exactly once")
        if query(f"SELECT count(*) FROM finance.gift_credit_events WHERE gift_credit_id={gift} "
                 "AND journal_entry_id IS NOT NULL;") != "1":
            raise RuntimeError("Concurrent confirmation did not preserve one ledger event")
        # Invitation claims serialize with rotation, cancellation and funding.
        first_subject, second_subject = uuid4(), uuid4()
        query(f"INSERT INTO identity.people(id) VALUES (938044),(938045); "
              f"INSERT INTO identity.identity_links(provider_subject,person_id) "
              f"VALUES ('{first_subject}',938044),('{second_subject}',938045);")

        def invited(digest):
            doc = json.loads(query(f"SET ROLE scope_runtime; SELECT finance.issue_gift_credit("
                                   f"{payer},'{uuid4()}',NULL,100,0,'YER',NULL);"))
            gift_id = doc["id"]
            result = query(f"SET ROLE scope_runtime; SELECT finance.issue_gift_credit_invitation("
                           f"{payer},{gift_id},'{uuid4()}','{digest}');")
            if json.loads(result) != {"issued": True}:
                raise RuntimeError("Invitation was not issued")
            return gift_id

        gift = invited("a" * 64)
        claim = f"SELECT finance.claim_gift_credit_invitation('{first_subject}','{'a' * 64}');"
        result = race(f"SET LOCAL ROLE scope_runtime; {claim}",
                      f"SELECT finance.claim_gift_credit_invitation('{second_subject}','{'a' * 64}');")
        if result != "404" or query(f"SELECT claimant_id FROM finance.gift_credit_invitations WHERE gift_id={gift} AND state='claimed';") != "938044":
            raise RuntimeError("Concurrent invitation claims selected multiple recipients")
        gift = invited("b" * 64)
        result = race(f"SET LOCAL ROLE scope_runtime; SELECT finance.issue_gift_credit_invitation("
                      f"{payer},{gift},'{uuid4()}','{'c' * 64}');",
                      f"SELECT finance.claim_gift_credit_invitation('{first_subject}','{'b' * 64}');")
        if result != "404":
            raise RuntimeError("A rotated invitation could be claimed")
        gift = invited("d" * 64)
        result = race(f"SET LOCAL ROLE scope_runtime; SELECT finance.cancel_gift_credit("
                      f"{payer},{gift},'{uuid4()}',NULL);",
                      f"SELECT finance.claim_gift_credit_invitation('{first_subject}','{'d' * 64}');")
        if result != "404":
            raise RuntimeError("A cancelled invitation could be claimed")
        gift = invited("e" * 64)
        result = race(f"SET LOCAL ROLE scope_runtime; SELECT finance.claim_gift_credit_invitation("
                      f"'{first_subject}','{'e' * 64}');",
                      f"SELECT finance.verify_gift_credit_recipient({payer},{gift},'{uuid4()}',938044);")
        if json.loads(result)["state"] != "active" or query(
                f"SELECT count(*) FROM finance.gift_credit_events WHERE gift_credit_id={gift} "
                "AND journal_entry_id IS NOT NULL;") != "1":
            raise RuntimeError("Claim and confirmation did not preserve a single debit")
        print("PASS gift invitation concurrent claims, rotation, cancellation and confirmation")
        print("PASS gift recipient retirement, concurrent cancellation and confirmation replay")
    finally:
        sql(f"DROP DATABASE {database};")
