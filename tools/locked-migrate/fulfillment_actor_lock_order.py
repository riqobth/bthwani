"""Exercise checkout replay against fulfillment event writes in PostgreSQL."""


def verify(sql, writer, finish, wait, sleeping, check):
    customer = "'19995501-0000-4000-8000-000000000001'"
    merchant = "'19995502-0000-4000-8000-000000000002'"
    operator = "'19995503-0000-4000-8000-000000000003'"
    captain = "'19995504-0000-4000-8000-000000000004'"
    second_captain = "'19995505-0000-4000-8000-000000000005'"
    third_captain = "'19995506-0000-4000-8000-000000000006'"
    fourth_captain = "'19995507-0000-4000-8000-000000000007'"
    requests = [f"'19995500-0000-4000-8000-{n:012d}'" for n in range(1, 11)]
    sql(f"""BEGIN;
      INSERT INTO identity.people VALUES (19995501),(19995502),(19995503),(19995504),(19995505),(19995506),(19995507);
      INSERT INTO identity.identity_links VALUES
       ({customer},19995501),({merchant},19995502),({operator},19995503),({captain},19995504),
       ({second_captain},19995505),({third_captain},19995506),({fourth_captain},19995507);
      INSERT INTO operators.operators VALUES (19995503,19995503,'active');
      INSERT INTO merchants.merchants VALUES (19995502,19995502,'active');
      INSERT INTO fulfillment.captains VALUES (19995504,true,now()+interval '1 hour'),
        (19995505,true,now()+interval '1 hour'),(19995506,true,now()+interval '1 hour'),
        (19995507,true,now()+interval '1 hour');
      DO $$ DECLARE city bigint; area bigint; store bigint; item bigint; o bigint; rev bigint;
      BEGIN
       city:=geography.create_city({operator},'YE','Actor lock city');
       area:=geography.create_service_area({operator},city,'Actor lock area');
       store:=merchants.create_draft({merchant},gen_random_uuid(),'Actor lock store');
       PERFORM merchants.save_categorized_draft({merchant},store,1,'Actor lock store','City','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='المطاعم'),'submitted');
       PERFORM merchants.review_submission({operator},store,2,'publish','');
       PERFORM merchants.set_store_availability({merchant},store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]);
       item:=catalog.create_item({merchant},store,gen_random_uuid(),'Actor lock item','piece',100,'YER',10,true);
       PERFORM finance.credit_customer_wallet({operator},19995501,gen_random_uuid(),1200,'YER');
       FOR n IN 1..10 LOOP
        o:=commerce.create_order_with_tender({customer},store,CASE n
          WHEN 1 THEN {requests[0]}::uuid WHEN 2 THEN {requests[1]}::uuid
          WHEN 3 THEN {requests[2]}::uuid WHEN 4 THEN {requests[3]}::uuid
          WHEN 5 THEN {requests[4]}::uuid WHEN 6 THEN {requests[5]}::uuid
          WHEN 7 THEN {requests[6]}::uuid WHEN 8 THEN {requests[7]}::uuid
          WHEN 9 THEN {requests[8]}::uuid ELSE {requests[9]}::uuid END,
          ARRAY[item],ARRAY[1],'delivery',area,'Street','Recipient','bthwani',NULL,NULL,NULL,'wallet');
        ASSERT o>0;
        ASSERT finance.hold_order_payment_fenced({customer},o,gen_random_uuid(),1,100,'YER')>0;
        ASSERT commerce.transition_store_order({merchant},store,o,1,'accept')=2;
        ASSERT commerce.transition_store_order({merchant},store,o,2,'mark_ready')=3;
        IF n IN (2,4) THEN
         rev:=fulfillment.transition({customer},o,3,'request',NULL); ASSERT rev>0;
         rev:=fulfillment.transition(CASE n WHEN 2 THEN {captain}::uuid ELSE {second_captain}::uuid END,
            o,rev,'claim',NULL); ASSERT rev>0;
         rev:=fulfillment.transition({merchant},o,rev,'authorize',store); ASSERT rev>0;
         rev:=fulfillment.transition(CASE n WHEN 2 THEN {captain}::uuid ELSE {second_captain}::uuid END,
            o,rev,'pickup',NULL); ASSERT rev>0;
        END IF;
        IF n IN (6,8) THEN
         rev:=fulfillment.offer_to_bthwani_captain({merchant},store,o,3,19995506); ASSERT rev>0;
        END IF;
        IF n IN (9,10) THEN
         rev:=fulfillment.transition({customer},o,3,'request',NULL); ASSERT rev>0;
        END IF;
       END LOOP;
      END $$;
      CREATE FUNCTION fulfillment.test_actor_lock_gate() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
       IF NEW.action IN ('request','receive','target_offer','reoffer_auto','claim') THEN
        PERFORM pg_advisory_xact_lock(1989550011);
       END IF;
       RETURN NEW;
      END $$;
      CREATE TRIGGER test_actor_lock_gate BEFORE INSERT ON fulfillment.events
       FOR EACH ROW EXECUTE FUNCTION fulfillment.test_actor_lock_gate();
      COMMIT;""")
    store = sql("SELECT so.store_id FROM merchants.store_owners so JOIN merchants.merchants m "
                "ON m.id=so.merchant_id WHERE m.person_id=19995502")
    item = sql(f"SELECT id FROM catalog.store_items WHERE store_id={store}")
    orders = [sql(f"SELECT id FROM commerce.orders WHERE request_id={key}") for key in requests]
    area = sql("SELECT id FROM geography.service_areas WHERE name='Actor lock area'")
    if not all(v.isdigit() for v in [store, item, area, *orders]):
        raise AssertionError("Actor lock fixture missing")

    def blocked(marker):
        return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                   f"AND wait_event_type='Lock' AND query LIKE '%{marker}%'") == "1"

    def wait_blocked(proc, marker):
        def ready():
            if proc.poll() is not None:
                result = finish(proc)
                raise AssertionError(f"{marker} exited before the lock gate: {result}")
            return blocked(marker)
        wait(ready)

    def gate_started():
        wait(lambda: sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                         "AND wait_event='PgSleep' AND query LIKE '%actor-lock-gate%'") == "1")

    def release_gate(gate):
        sql("SELECT pg_cancel_backend(pid) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
            "AND wait_event='PgSleep' AND query LIKE '%actor-lock-gate%'")
        finish(gate)

    def evidence(order):
        return sql(f"""SELECT jsonb_build_object(
          'order',jsonb_build_array(o.id,o.request_id,o.customer_person_id,o.store_id,o.currency,o.total_minor),
          'items',(SELECT jsonb_agg(to_jsonb(i) ORDER BY i.item_id) FROM commerce.order_items i WHERE i.order_id=o.id),
          'attempt',(SELECT to_jsonb(a) FROM finance.order_payment_attempts a WHERE a.order_id=o.id),
          'hold',(SELECT to_jsonb(h) FROM finance.journal_entries h WHERE h.idempotency_key='order_hold:'||o.id::text),
          'postings',(SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM finance.postings p
                      JOIN finance.journal_entries h ON h.id=p.entry_id
                      WHERE h.idempotency_key='order_hold:'||o.id::text))
          FROM commerce.orders o WHERE o.id={order}""")

    actions = ("request", "receive", "request", "receive", "target_offer", "reoffer_auto",
               "target_offer", "reoffer_auto", "claim", "claim")
    for index, (order, key, action) in enumerate(zip(orders, requests, actions)):
        revision = sql(f"SELECT revision FROM commerce.orders WHERE id={order}")
        proof = sql(f"SELECT quote_literal(handoff_code) FROM fulfillment.deliveries WHERE order_id={order}") if action == "receive" else "NULL"
        before = evidence(order)
        claimant = third_captain if index == 8 else fourth_captain
        gate = writer("/* actor-lock-gate */ SELECT pg_advisory_lock(1989550011); SELECT pg_sleep(60);")
        gate_started()
        merchant_action = action in ("target_offer", "reoffer_auto")
        if action == "target_offer":
            transition_sql = f"SELECT fulfillment.offer_to_bthwani_captain({merchant},{store},{order},{revision},19995506);"
        elif action == "reoffer_auto":
            transition_sql = f"SELECT fulfillment.reoffer_automatic({merchant},{store},{order},{revision});"
        elif action == "claim":
            transition_sql = f"SELECT fulfillment.claim_with_vehicle({claimant},{order},{revision},NULL,NULL,NULL);"
        else:
            transition_sql = f"SELECT fulfillment.act({customer},{order},{revision},'{action}',{proof});"
        replay_actor = claimant if action == "claim" else merchant if merchant_action else customer
        replay_sql = (f"SELECT commerce.create_order_with_tender({replay_actor},{store},{key},ARRAY[{item}]::bigint[],"
                      f"ARRAY[1],'delivery',{area},'Street','Recipient','bthwani',NULL,NULL,NULL,'wallet');")
        fulfillment_first = index in (0, 1, 4, 5, 8)
        if fulfillment_first:
            transition = writer(f"/* actor-lock-transition-{action} */ BEGIN; SET LOCAL ROLE scope_runtime; "
                                + transition_sql + " COMMIT;")
            wait_blocked(transition, f"actor-lock-transition-{action}")
            replay = writer(f"/* actor-lock-replay-{action} */ SET ROLE scope_runtime; " + replay_sql)
            wait_blocked(replay, f"actor-lock-replay-{action}")
        else:
            if action == "receive":
                # Hold only the checkout Person lock at the gate. The receipt
                # must wait before taking the order, so checkout can proceed.
                replay = writer(f"/* actor-lock-replay-{action} */ BEGIN; "
                                "SELECT id FROM identity.people WHERE id=19995501 FOR UPDATE; "
                                "SELECT pg_advisory_xact_lock(1989550011); SET LOCAL ROLE scope_runtime; "
                                + replay_sql + " COMMIT;")
            else:
                replay = writer(f"/* actor-lock-replay-{action} */ BEGIN; SET LOCAL ROLE scope_runtime; "
                                + replay_sql + " RESET ROLE; SELECT pg_advisory_xact_lock(1989550011); COMMIT;")
            wait_blocked(replay, f"actor-lock-replay-{action}")
            transition = writer(f"/* actor-lock-transition-{action} */ BEGIN; SET LOCAL ROLE scope_runtime; "
                                + transition_sql + " COMMIT;")
            wait_blocked(transition, f"actor-lock-transition-{action}")
        release_gate(gate)
        a, b = finish(transition), finish(replay)
        if a[0] or b[0]:
            raise AssertionError(f"{action} and checkout replay failed: {a[2]} {b[2]}")
        replay_result = b[1].splitlines()[-1 if index == 3 else 0].strip()
        actor_id = (19995506 if index == 8 else 19995507) if action == "claim" else 19995502 if merchant_action else 19995501
        check(f"{action} and checkout replay preserve evidence with {'fulfillment' if fulfillment_first else 'checkout'} first",
              replay_result == ("-1" if merchant_action or action == "claim" else order) and int(a[1].strip()) > int(revision) and
              sql(f"SELECT count(*) FROM fulfillment.events WHERE order_id={order} AND action='{action}' AND actor_id={actor_id}") == "1" and
              before == evidence(order))
    sql("DROP TRIGGER test_actor_lock_gate ON fulfillment.events; DROP FUNCTION fulfillment.test_actor_lock_gate();")
