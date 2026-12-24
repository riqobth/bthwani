"""Exercise refund, authority revocation and payout against separate database sessions."""
import json


def verify(sql, writer, finish, wait, sleeping, check):
    actor = "'19998001-0000-4000-8000-000000000001'"
    merchant = "'19998002-0000-4000-8000-000000000001'"
    order = sql("SELECT id FROM commerce.orders WHERE request_id='19998000-0000-4000-8000-000000000011'")
    percent = sql("SELECT id FROM commerce.orders WHERE request_id='19998000-0000-4000-8000-000000000012'")
    if not order.isdigit() or not percent.isdigit():
        raise AssertionError("Concurrent refund orders are missing")
    item = sql("SELECT item_id FROM commerce.order_items WHERE order_id=" + order)
    if not item.isdigit():
        raise AssertionError("Concurrent refund item is missing")
    version = sql(f"SELECT finance.read_inspected_wallet_refund({actor},{order},{item})->>'evidenceVersion'")
    percent_version = sql(f"SELECT finance.read_inspected_wallet_refund({actor},{percent},{item})->>'evidenceVersion'")
    if len(version) != 64 or len(percent_version) != 64:
        raise AssertionError("Concurrent refund fixture lacks eligible evidence")

    def refund(target, key, evidence):
        return f"SELECT finance.refund_inspected_wallet_order({actor},{target},{item},'{key}','{evidence}','full_return_verified');"

    def blocked(marker):
        return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                   f"AND wait_event_type='Lock' AND query LIKE '%{marker}%'") == "1"

    # The marker is part of the active statement so waiters can be identified.
    key = "19998000-0000-4000-8000-000000000021"
    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + refund(order, key, version) + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    retry = writer("/* coupon-refund-retry */ SET ROLE scope_runtime; " + refund(order, key, version))
    wait(lambda: blocked("coupon-refund-retry"))
    a, b = finish(first), finish(retry)
    check("Concurrent coupon refund replay returns one immutable receipt",
          a[0] == b[0] == 0 and json.loads(a[1].splitlines()[0]) == json.loads(b[1].strip())
          and sql(f"SELECT count(*) FROM finance.inspected_wallet_refunds WHERE order_id={order}") == "1")

    active = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + refund(order, key, version) + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    revoke = writer("/* coupon-refund-revoke */ UPDATE finance.synthetic_refund_approvers SET enabled=false WHERE person_id=19998001;")
    wait(lambda: blocked("coupon-refund-revoke"))
    a, b = finish(active), finish(revoke)
    # Some callers include psql's SET command tag and some use quiet mode.
    replay = sql("SET ROLE scope_runtime; " + refund(order, key, version)).splitlines()[-1]
    check("Coupon refund authority revocation serializes and denies receipt replay",
          a[0] == b[0] == 0 and replay == "403")
    sql("UPDATE finance.synthetic_refund_approvers SET enabled=true WHERE person_id=19998001;")
    store = sql(f"SELECT store_id FROM commerce.orders WHERE id={percent}")
    if not store.isdigit():
        raise AssertionError("Concurrent refund Store is missing")
    active = writer("BEGIN; SET LOCAL ROLE scope_runtime; "
                    + refund(percent, "19998000-0000-4000-8000-000000000023", percent_version)
                    + " SELECT pg_sleep(3); ROLLBACK;")
    wait(lambda: sleeping() == "1")
    transfer = writer(f"/* coupon-refund-owner */ UPDATE merchants.store_owners SET merchant_id=19998004 WHERE store_id={store};")
    wait(lambda: blocked("coupon-refund-owner"))
    a, b = finish(active), finish(transfer)
    mismatched = sql(f"SELECT finance.read_inspected_wallet_refund({actor},{percent},{item})")
    check("Refund serializes Store ownership and denies a mismatched settlement beneficiary",
          a[0] == b[0] == 0 and mismatched == "409")
    sql(f"UPDATE merchants.store_owners SET merchant_id=19998002 WHERE store_id={store}; "
        "INSERT INTO finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id) "
        "VALUES ('synthetic-a','19998000-0000-4000-8000-000000000031',19998002,19998002); "
        "INSERT INTO finance.synthetic_merchant_wallet_versions(merchant_id,person_id,provider,version,wallet_ref) "
        "VALUES (19998002,19998002,'synthetic-a',0,'19998000-0000-4000-8000-000000000031');")
    # A real synthetic payout reserves nearly all available Merchant credit.
    # The refund must recheck funds after the payout commits its account lock.
    amount = int(sql("SELECT balance_minor FROM finance.accounts WHERE owner_type='merchant' AND owner_id=19998002 "
                     "AND account_kind='available' AND currency='YER'")) - 100
    payout = writer("BEGIN; SET LOCAL ROLE scope_runtime; "
                    f"SELECT finance.request_merchant_synthetic_payout({merchant},'19998000-0000-4000-8000-000000000032',"
                    f"'synthetic-a','YER',{amount},0); SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    competing = writer("/* coupon-refund-payout */ SET ROLE scope_runtime; "
                       + refund(percent, "19998000-0000-4000-8000-000000000022", percent_version))
    wait(lambda: blocked("coupon-refund-payout"))
    a, b = finish(payout), finish(competing)
    check("Coupon refund rechecks available funds after concurrent payout reservation",
          a[0] == b[0] == 0 and b[1].strip() == "409"
          and sql(f"SELECT count(*) FROM finance.inspected_wallet_refunds WHERE order_id={percent}") == "0"
          and sql("SELECT balance_minor FROM finance.accounts WHERE owner_type='merchant' AND owner_id=19998002 "
                  "AND account_kind='available' AND currency='YER'") == "100")
