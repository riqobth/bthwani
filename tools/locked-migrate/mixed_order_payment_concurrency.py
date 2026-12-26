"""Exercise mixed payment against competing transactions in disposable PostgreSQL."""
import json


def verify(sql, writer, finish, wait, sleeping, check):
    op = "'19998401-0000-4000-8000-000000000001'"
    merchant = "'19998402-0000-4000-8000-000000000002'"
    customer = "'19998403-0000-4000-8000-000000000003'"
    captain = "'19998404-0000-4000-8000-000000000004'"
    version = "'19998400-0000-4000-8000-000000000001'"
    sql(f"""BEGIN;
      INSERT INTO identity.people VALUES (19998401),(19998402),(19998403),(19998404);
      INSERT INTO identity.identity_links VALUES
        ({op},19998401),({merchant},19998402),({customer},19998403),({captain},19998404);
      INSERT INTO operators.operators VALUES (19998401,19998401,'active');
      INSERT INTO merchants.merchants VALUES (19998402,19998402,'active');
      INSERT INTO fulfillment.captains(person_id,active,available_until)
        VALUES (19998404,true,now()+interval '1 hour');
      DO $$ DECLARE c bigint; a bigint; s bigint; i bigint;
      BEGIN
        c:=geography.create_city({op},'YE','Mixed race city');
        a:=geography.create_service_area({op},c,'Mixed race area');
        s:=merchants.create_draft({merchant},gen_random_uuid(),'Mixed race store');
        PERFORM merchants.save_categorized_draft({merchant},s,1,'Mixed race store','City','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='المطاعم'),'submitted');
        PERFORM merchants.review_submission({op},s,2,'publish','');
        PERFORM merchants.set_store_availability({merchant},s,1,true,'',true,true,next_service_area_ids=>ARRAY[a]);
        i:=catalog.create_item({merchant},s,gen_random_uuid(),'Mixed race item','piece',500,'YER',30,true);
        INSERT INTO finance.store_agreement_versions
          (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
          VALUES({version},s,'YER',400,'order_total','platform','mixed','truncate_minor',
            tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
        INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
          VALUES({version},19998402,gen_random_uuid());
        INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
          VALUES({version},19998402,19998401,gen_random_uuid());
        INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
          SELECT id,store_id,currency,effective,19998401,gen_random_uuid()
            FROM finance.store_agreement_versions WHERE id={version};
        PERFORM finance.credit_customer_wallet({op},19998403,gen_random_uuid(),5000,'YER');
        INSERT INTO finance.synthetic_captain_pay_policies(request_id,currency,amount_minor,funding,approved_by)
          VALUES(gen_random_uuid(),'YER',50,'platform',19998401);
      END $$;
      COMMIT;""")
    store = sql("SELECT so.store_id FROM merchants.store_owners so JOIN merchants.merchants m "
                "ON m.id=so.merchant_id WHERE m.person_id=19998402")
    item = sql(f"SELECT id FROM catalog.store_items WHERE store_id={store}")
    area = sql("SELECT id FROM geography.service_areas WHERE name='Mixed race area'")
    if not all(value.isdigit() for value in (store, item, area)):
        raise AssertionError("Mixed race Store, item or area missing")

    def key(n):
        return f"19998400-0000-4000-8000-{n:012d}"

    def create(n):
        return (f"SELECT commerce.create_order_with_mixed_tender({customer},{store},'{key(n)}',"
                f"ARRAY[{item}]::bigint[],ARRAY[1],'delivery',{area},'Street','Recipient','bthwani',"
                "NULL,NULL,NULL,true,NULL,NULL,NULL,300);")

    orders = []
    for n in range(1, 6):
        order = sql("SET ROLE scope_runtime; " + create(n)).splitlines()[-1]
        if not order.isdigit() or int(order) < 1:
            raise AssertionError("Mixed race order missing")
        orders.append(order)
    duplicate, cross_first, cross_second, cancelled, delivered = orders

    def pay(order, n):
        return f"SELECT finance.hold_order_payment_fenced({customer},{order},'{key(n)}',1,500,'YER');"

    def blocked(marker):
        return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                   f"AND wait_event_type='Lock' AND query LIKE '%{marker}%'") == "1"

    def value(output):
        return next((line.strip() for line in output.splitlines()
                     if line.strip().lstrip("-").isdigit() or line.startswith("{")), "")

    def concurrent(first_sql, second_sql, marker):
        first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + first_sql + " SELECT pg_sleep(3); COMMIT;")
        wait(lambda: sleeping() == "1")
        second = writer(f"/* {marker} */ SET ROLE scope_runtime; " + second_sql)
        wait(lambda: blocked(marker))
        a, b = finish(first), finish(second)
        if a[0] or b[0]:
            raise AssertionError(f"Mixed race {marker} failed: {a[2]} {b[2]}")
        return value(a[1]), value(b[1])

    a, b = concurrent(pay(duplicate, 21), pay(duplicate, 21), "mixed-duplicate")
    check("Concurrent mixed hold replays one wallet share", a == b and a.isdigit() and int(a) > 0 and
          sql(f"SELECT amount_minor FROM finance.journal_entries WHERE idempotency_key='order_hold:{duplicate}'") == "300")
    a, b = concurrent(pay(cross_first, 22), pay(cross_second, 22), "mixed-cross-order")
    check("Concurrent mixed request reuse cannot debit another order", a.isdigit() and int(a) > 0 and b == "-1" and
          sql(f"SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_hold:{cross_second}'") == "0")
    a, b = concurrent(pay(cancelled, 23), f"SELECT commerce.cancel_customer_order({customer},{cancelled},1);",
                      "mixed-cancel-after-hold")
    check("Concurrent mixed cancellation releases only the wallet share", a.isdigit() and int(a) > 0 and b == "2" and
          sql(f"SELECT amount_minor FROM finance.journal_entries WHERE idempotency_key='order_release:{cancelled}'") == "300" and
          sql(f"SELECT finance.read_order_payment_attempt({customer},{cancelled},'{key(23)}')->>'state'") == "released")

    sql("SET ROLE scope_runtime; " + pay(delivered, 24))
    # Create synthetic Captain funds as a balanced ledger entry before assigning.
    sql(f"""BEGIN; DO $$ DECLARE acc bigint; clearing bigint; entry bigint;
      BEGIN
        acc:=finance.ensure_account('captain',19998404,'available','YER');
        clearing:=finance.ensure_account('platform',0,'clearing','YER');
        entry:=finance.next_entry('mixed_race_captain','topup',19998404,'YER',200);
        INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-200),(entry,acc,200);
        UPDATE finance.accounts SET balance_minor=balance_minor-200 WHERE id=clearing;
        UPDATE finance.accounts SET balance_minor=balance_minor+200 WHERE id=acc;
        UPDATE commerce.orders SET status='ready' WHERE id={delivered};
      END $$; COMMIT;""")
    for actor, action in ((customer, "request"), (captain, "claim"), (merchant, "authorize"),
                          (captain, "pickup"), (customer, "receive")):
        revision = sql(f"SELECT revision FROM commerce.orders WHERE id={delivered}")
        proof = sql(f"SELECT quote_literal(handoff_code) FROM fulfillment.deliveries WHERE order_id={delivered}") if action == "receive" else "NULL"
        command = (f"commerce.transition_store_order({actor},{store},{delivered},{revision},'authorize')"
                   if action == "authorize" else
                   f"fulfillment.act({actor},{delivered},{revision},'{action}',{proof})")
        result = sql(f"SET ROLE scope_runtime; SELECT {command};").splitlines()[-1]
        if not result.isdigit() or int(result) < 1:
            raise AssertionError(f"Mixed delivery transition failed: {action} {result}")
    collect = f"SELECT finance.record_cod_collection({captain},{delivered},'{key(25)}');"
    a, b = concurrent(collect, collect, "mixed-collection-replay")
    check("Concurrent mixed cash collection replays exact custody", json.loads(a) == json.loads(b) and
          json.loads(a)["status"] == "collected" and
          sql(f"SELECT amount_minor FROM finance.cod_custody WHERE order_id={delivered}") == "200" and
          sql(f"SELECT count(*) FROM finance.cod_custody WHERE order_id={delivered}") == "1")
    settle = f"SELECT finance.settle_order_by_policy({op},{delivered});"
    a, b = concurrent(settle, settle, "mixed-settlement-replay")
    check("Concurrent mixed settlement consumes both sources once", a == b and a.isdigit() and int(a) > 0 and
          sql(f"SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_settle:{delivered}'") == "1" and
          sql(f"SELECT finance.read_order_payment_attempt({customer},{delivered},'{key(24)}')->>'state'") == "settled")
    check("Mixed race ledger entries balance",
          sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0) p") == "0")
