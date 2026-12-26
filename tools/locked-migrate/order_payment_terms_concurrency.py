"""Exercise fenced payment against concurrent writes in disposable PostgreSQL."""


def verify(sql, writer, finish, wait, sleeping, check):
    customer = "'19998501-0000-4000-8000-000000000001'"
    merchant = "'19998502-0000-4000-8000-000000000002'"
    operator = "'19998503-0000-4000-8000-000000000003'"
    other = "'19998504-0000-4000-8000-000000000004'"
    sql(f"""BEGIN;
      INSERT INTO identity.people VALUES (19998501),(19998502),(19998503),(19998504);
      INSERT INTO identity.identity_links VALUES
       ({customer},19998501),({merchant},19998502),({operator},19998503),({other},19998504);
      INSERT INTO operators.operators VALUES (19998503,19998503,'active');
      INSERT INTO merchants.merchants VALUES (19998502,19998502,'active');
      DO $$ DECLARE c bigint; a bigint; s bigint;
      BEGIN
        c:=geography.create_city({operator},'YE','Order payment race city');
        a:=geography.create_service_area({operator},c,'Order payment race area');
        s:=merchants.create_draft({merchant},gen_random_uuid(),'Order payment race store');
        PERFORM merchants.save_categorized_draft({merchant},s,1,'Order payment race store','City','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='المطاعم'),'submitted');
        PERFORM merchants.review_submission({operator},s,2,'publish','');
        PERFORM merchants.set_store_availability({merchant},s,1,true,'',true,true,next_service_area_ids=>ARRAY[a]);
        PERFORM catalog.create_item({merchant},s,gen_random_uuid(),'Payment race item','piece',100,'YER',30,true);
        PERFORM finance.credit_customer_wallet({operator},19998501,gen_random_uuid(),5000,'YER');
        PERFORM finance.credit_customer_wallet({operator},19998504,gen_random_uuid(),500,'YER');
      END $$;
      COMMIT;""")
    store = sql("SELECT so.store_id FROM merchants.store_owners so JOIN merchants.merchants m "
                "ON m.id=so.merchant_id WHERE m.person_id=19998502")
    item = sql(f"SELECT id FROM catalog.store_items WHERE store_id={store}")
    if not store.isdigit() or not item.isdigit():
        raise AssertionError("Payment race Store or item missing")
    orders = []
    for n in range(1, 11):
        actor = other if n == 8 else customer
        request = f"'19998500-0000-4000-8000-{n:012d}'"
        order = sql(f"SELECT commerce.create_order_with_tender({actor},{store},{request},"
                    f"ARRAY[{item}]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet')")
        if not order.isdigit() or int(order) < 1:
            raise AssertionError("Payment race order missing")
        orders.append(order)
    (duplicate, cross_first, cross_second, cancel_first, pay_first, settled,
     revoked, revoked_first, checkout_first, checkout_after_pay) = orders

    def pay(order, key, actor=customer):
        return (f"SELECT finance.hold_order_payment_fenced({actor},{order},'{key}',1,100,'YER');")

    def key(n):
        return f"19998500-0000-4000-8000-{n:012d}"

    def checkout(request):
        return (f"SELECT commerce.create_order_with_tender({customer},{store},'{key(request)}',"
                f"ARRAY[{item}]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');")

    def blocked(marker):
        return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                   f"AND wait_event_type='Lock' AND query LIKE '%{marker}%'") == "1"

    def value(output):
        return next((line.strip() for line in output.splitlines() if line.strip().lstrip("-").isdigit()), "")

    def concurrent(first_sql, second_sql, marker):
        first = writer("BEGIN; " + first_sql + " SELECT pg_sleep(3); COMMIT;")
        wait(lambda: sleeping() == "1")
        second = writer(f"/* {marker} */ " + second_sql)
        wait(lambda: blocked(marker))
        a, b = finish(first), finish(second)
        if a[0] != 0 or b[0] != 0:
            raise AssertionError(f"Payment race {marker} failed: {a[2]} {b[2]}")
        return value(a[1]), value(b[1])

    a, b = concurrent("SET LOCAL ROLE scope_runtime; " + pay(duplicate, key(21)),
                      "SET ROLE scope_runtime; " + pay(duplicate, key(21)), "payment-duplicate")
    check("Concurrent same payment request replays one hold", a == b and a.isdigit() and int(a) > 0 and
          sql(f"SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_hold:{duplicate}'") == "1")
    a, b = concurrent("SET LOCAL ROLE scope_runtime; " + pay(cross_first, key(22)),
                      "SET ROLE scope_runtime; " + pay(cross_second, key(22)), "payment-cross-order")
    check("Concurrent cross-order request reuse cannot debit the second order", a.isdigit() and int(a) > 0 and b == "-1" and
          sql(f"SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_hold:{cross_second}'") == "0")
    a, b = concurrent(f"SET LOCAL ROLE scope_runtime; SELECT commerce.cancel_customer_order({customer},{cancel_first},1);",
                      "SET ROLE scope_runtime; " + pay(cancel_first, key(23)), "payment-after-cancel")
    check("Cancellation wins before payment without debit", a == "2" and b == "-1" and
          sql(f"SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_hold:{cancel_first}'") == "0")
    a, b = concurrent("SET LOCAL ROLE scope_runtime; " + pay(pay_first, key(24)),
                      f"SET ROLE scope_runtime; SELECT commerce.cancel_customer_order({customer},{pay_first},1);",
                      "cancel-after-payment")
    state = sql(f"SELECT finance.read_order_payment_attempt({customer},{pay_first},'{key(24)}')->>'state'")
    check("Cancellation after payment releases the original hold", a.isdigit() and int(a) > 0 and b == "2" and state == "released")

    sql("SET ROLE scope_runtime; " + pay(settled, key(25)) +
        f" SELECT commerce.transition_store_order({merchant},{store},{settled},1,'accept');"
        f" SELECT commerce.transition_store_order({merchant},{store},{settled},2,'mark_ready');"
        f" SELECT commerce.transition_store_order({merchant},{store},{settled},3,'complete');")
    a, b = concurrent(f"SET LOCAL ROLE scope_runtime; SELECT finance.settle_completed_order({merchant},{store},{settled},500);",
                      "SET ROLE scope_runtime; " + pay(settled, key(25)), "payment-after-settlement")
    state = sql(f"SELECT finance.read_order_payment_attempt({customer},{settled},'{key(25)}')->>'state'")
    check("Settlement wins before replay and remains readable", a.isdigit() and int(a) > 0 and b == "-1" and state == "settled")

    # Hold the Person in a separate transaction before checkout replays the
    # existing order. An unfenced lock order lets payment lock the order first
    # and then wait for its Person FK, deadlocking the checkout replay.
    gate = writer("/* payment-checkout-gate */ SELECT pg_advisory_lock(1999850109); SELECT pg_sleep(60);")
    wait(lambda: sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                     "AND wait_event='PgSleep' AND query LIKE '%payment-checkout-gate%'") == "1")
    first = writer("/* payment-checkout-person-first */ BEGIN; DO $$ BEGIN "
                   "PERFORM 1 FROM identity.people WHERE id=19998501 FOR UPDATE; "
                   "PERFORM pg_advisory_xact_lock(1999850109); END $$; "
                   "SET LOCAL ROLE scope_runtime; " + checkout(9) + " COMMIT;")
    wait(lambda: blocked("payment-checkout-person-first"))
    second = writer("/* payment-checkout-pay */ SET ROLE scope_runtime; " + pay(checkout_first, key(29)))
    wait(lambda: blocked("payment-checkout-pay"))
    sql("SELECT pg_cancel_backend(pid) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
        "AND wait_event='PgSleep' AND query LIKE '%payment-checkout-gate%'")
    finish(gate)  # The deliberate cancellation releases the gate's session lock.
    a, b = finish(first), finish(second)
    check("Checkout replay holding Person completes before payment without deadlock",
          a[0] == 0 and b[0] == 0 and value(a[1]) == checkout_first and
          value(b[1]).isdigit() and int(value(b[1])) > 0 and
          sql(f"SELECT finance.read_order_payment_attempt({customer},{checkout_first},'{key(29)}')->>'state'") == "held")

    a, b = concurrent("SET LOCAL ROLE scope_runtime; " + pay(checkout_after_pay, key(30)),
                      "SET ROLE scope_runtime; " + checkout(10), "checkout-after-payment")
    check("Payment holding Person completes before checkout replay without deadlock",
          a.isdigit() and int(a) > 0 and b == checkout_after_pay and
          sql(f"SELECT finance.read_order_payment_attempt({customer},{checkout_after_pay},'{key(30)}')->>'state'") == "held")

    a, _ = concurrent("SET LOCAL ROLE scope_runtime; " + pay(revoked, key(26)),
                      f"DELETE FROM identity.identity_links WHERE provider_subject={customer};", "payment-revoke-after")
    denied = sql("SET ROLE scope_runtime; " + pay(revoked, key(26))).splitlines()[-1]
    check("Identity revocation waits for payment and denies later replay", a.isdigit() and int(a) > 0 and denied == "0")
    _, b = concurrent(f"DELETE FROM identity.identity_links WHERE provider_subject={other};",
                      "SET ROLE scope_runtime; " + pay(revoked_first, key(27), other), "payment-after-revoke")
    check("Revocation winning the race prevents any debit", b == "0" and
          sql(f"SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_hold:{revoked_first}'") == "0")
    check("All payment-race journal postings balance",
          sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0) p") == "0")
