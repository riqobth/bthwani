"""Focused synthetic Captain earnings qualification using isolated owner fixtures."""
import concurrent.futures
import pathlib
import subprocess
import uuid
import json
import os
from postman_evidence import run_collection
from order_payment import pay_order


def qualify_captain_earnings(url, origins, merchant, customer, operator, store, zone, item,
                             call, get, sql, check, token, register, credit_fixture, seed_item):
    uid = lambda: str(uuid.uuid4())
    captain = register(4)
    ungranted = register(5)
    sql(f"INSERT INTO identity.people VALUES (4); INSERT INTO identity.identity_links VALUES ('{captain[0]}',4); "
        f"INSERT INTO identity.people VALUES (5); INSERT INTO identity.identity_links VALUES ('{ungranted[0]}',5); "
        "INSERT INTO operators.operators(id,person_id,state) VALUES (5,5,'active')")
    check('Captain admitted and available',
          call(url, '/operator/captains/4', 'PUT', {'active': True}, token(operator[1]))[0] == 200 and
          call(url, '/captain/availability', 'PUT', {'revision': '1', 'minutes': 60}, token(captain[1]))[0] == 200)
    policies = '/operator/captain-pay-policies'
    earnings = '/captain/earnings'
    queue = '/operator/captain-earnings'
    approve = lambda body, session=operator[1]: call(url, policies, 'POST', body, token(session))
    sample = {'requestId': uid(), 'currency': 'YER', 'amountMinor': 150}
    sql(f"""INSERT INTO finance.store_agreement_versions
      (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
      VALUES ('a2380000-0000-4000-8000-000000000001',{store},'YER',400,'order_total','platform','wallet',
        'truncate_minor',tstzrange(now()-interval '1 hour',now()+interval '1 day','[)'),'synthetic_preview');
      INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
        VALUES ('a2380000-0000-4000-8000-000000000001',1,gen_random_uuid());
      INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
        VALUES ('a2380000-0000-4000-8000-000000000001',1,3,gen_random_uuid());
      INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
        SELECT id,store_id,currency,effective,3,gen_random_uuid() FROM finance.store_agreement_versions
        WHERE id='a2380000-0000-4000-8000-000000000001';""")
    check('Customer wallet funded', credit_fixture(
        {'requestId': uid(), 'personId': 2, 'amountMinor': 500, 'currency': 'YER'}, token(operator[1]))[0] == 200)

    def create_delivery(store_id, item_id, cash=False, claim=True):
        body = {'requestId': uid(), 'storeId': store_id, 'handoverMethod': 'delivery',
                'deliverySource': 'bthwani', 'deliveryDestination': {
                    'serviceAreaId': zone['id'], 'address': 'شارع الاختبار', 'recipientName': 'اختبار'},
                'items': [{'itemId': item_id, 'quantity': 1}]}
        if cash:
            body.update(paymentMode='cash', riskConfirmed=True)
            body['items'][0]['expected'] = {'title': 'صنف نقدي', 'unit': 'قطعة', 'priceMinor': 250, 'currency': 'YER'}
        status, order = call(url, '/orders', 'POST', body, token(customer[1]))
        check(f'delivery order created ({status})', status == 200)
        oid = order['id']
        if not cash:
            check('wallet order funded', pay_order(call, url, oid, uid(), token(customer[1]))[0] == 200)
        def merchant_step(action, revision):
            return call(url, f'/stores/{store_id}/orders/{oid}/transition', 'POST',
                        {'action': action, 'revision': str(revision)}, token(merchant[1]))[0]
        def delivery(who, action, revision, **extra):
            return call(url, f'/orders/{oid}/delivery', 'POST',
                        {'action': action, 'revision': str(revision), **extra}, token(who[1]))[0]
        check('delivery prepared and offered',
              merchant_step('accept', 1) == merchant_step('mark_ready', 2) ==
              delivery(customer, 'request', 3) == 200)
        if claim:
            check('delivery claimed', delivery(captain, 'claim', 4) == 200)
        return oid, merchant_step, delivery

    sql("INSERT INTO finance.synthetic_captain_pay_approvers(person_id) VALUES (3)")
    for label, actual, expected in [
        ('earnings missing session', call(url, earnings)[0], 401),
        ('policies missing session', call(url, policies)[0], 401),
        ('Customer cannot read Captain earnings', get(earnings, customer[1])[0], 404),
        ('Captain cannot read Operator earnings', get(queue, captain[1])[0], 403),
        ('Captain cannot read policies', get(policies, captain[1])[0], 403),
        ('Captain cannot approve policies', approve(sample, captain[1])[0], 403),
        ('ungranted Operator cannot read policies', get(policies, ungranted[1])[0], 403),
        ('ungranted Operator cannot approve policies', approve(sample, ungranted[1])[0], 403),
    ]:
        check(f'{label} ({actual})', actual == expected)
    check('policy input rejects invalid values without creating records',
          all(approve({**sample, **change})[0] == 400 for change in
              ({'amountMinor': 0}, {'currency': 'yer'}, {'requestId': 'invalid'}, {'amountMinor': 1.5})) and
          get(policies, operator[1]) == (200, []))
    node = os.environ['BTHWANI_NODE']
    support = pathlib.Path(os.environ['BTHWANI_WORKTREE']) / 'tests/journeys/support/captain-earnings-browser.cjs'
    def browser(mode, order=None, version=None):
        subprocess.run([node, support], input=json.dumps(
            [mode, origins['captain'], origins['operator'], captain[2:], operator[2:], order, ungranted[2:], version]),
            text=True, timeout=150, check=True)

    oid, step, delivery = create_delivery(store, item['id'], claim=False)
    browser('missing', oid)
    check('missing policy blocks assignment without writing pay evidence',
          delivery(captain, 'claim', 4) == 422 and
          sql(f"SELECT count(*) FROM finance.synthetic_captain_pay_assignments WHERE order_id={oid}") == '0')
    browser('policy')
    rows = get(policies, operator[1])[1]
    check('browser approval was recorded once', len(rows) == 1 and rows[0]['amountMinor'] == 150)
    first = rows[0]
    original = {'requestId': first['requestId'], 'currency': 'YER', 'amountMinor': 150}
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        replays = list(pool.map(lambda _: approve(original), range(2)))
    check('concurrent identical policy approvals replay the original receipt',
          replays == [(200, first), (200, first)] and approve({**original, 'amountMinor': 151})[0] == 409)
    check('original offer can be claimed after policy approval', delivery(captain, 'claim', 4) == 200)
    pending = get(earnings, captain[1])[1]
    check('claim captures the original policy without confirming earnings',
          len(pending['pending']) == 1 and pending['pending'][0]['orderId'] == oid and
          pending['pending'][0]['policyVersion'] == first['version'] and not pending['receipts'])
    second_body = {'requestId': uid(), 'currency': 'YER', 'amountMinor': 180}
    status, second = approve(second_body)
    check('new policy is approved after the first assignment', status == 200 and second['version'] > first['version'])
    check('pickup authorized', step('authorize', 5) == delivery(captain, 'pickup', 6) == 200)
    proof = get('/orders/deliveries', captain[1])[1][0]['handoffCode']
    check('Customer confirms wallet delivery', delivery(customer, 'receive', 7, handoffCode=proof) == 200)
    confirmed = get(earnings, captain[1])[1]
    check('wallet completion credits captured policy exactly once',
          len(confirmed['receipts']) == 1 and not confirmed['pending'] and
          confirmed['receipts'][0]['amountMinor'] == 150 and confirmed['receipts'][0]['policyVersion'] == first['version'] and
          confirmed['balances'] == [{'currency': 'YER', 'confirmedMinor': 150, 'codReservedMinor': 0, 'availableMinor': 150}] and
          delivery(customer, 'receive', 7, handoffCode=proof) == 200 and
          sql(f"SELECT count(*) FROM finance.synthetic_captain_earnings WHERE order_id={oid}") == '1')
    browser('confirmed', oid)

    # Separate Store agreement enables cash without changing the wallet agreement.
    status, draft = call(url, '/stores', 'POST', {'requestId': uid(), 'name': 'متجر النقد'}, token(merchant[1]))
    check('cash Store draft created', status == 200)
    cash_store = draft['id']
    check('cash Store published',
          call(url, f'/stores/{cash_store}/draft', 'PUT', {'name': 'متجر النقد', 'city': 'عدن',
               'address': 'شارع 1', 'activity': 'بقالة', 'stage': 'submitted', 'revision': '1'}, token(merchant[1]))[0] == 200 and
          call(url, f'/operator/store-submissions/{cash_store}/decision', 'POST',
               {'decision': 'publish', 'note': '', 'revision': '2'}, token(operator[1]))[0] == 200)
    availability = get(f'/stores/{cash_store}/availability?includeDeliverySources=true', merchant[1])[1]
    check('cash Store serves delivery area',
          call(url, f'/stores/{cash_store}/availability', 'PUT', {'acceptingOrders': True, 'pauseReason': '',
               'pickupEnabled': True, 'deliveryEnabled': True, 'storeDeliveryEnabled': False,
               'platformDeliveryEnabled': True, 'serviceAreaIds': [zone['id']],
               'revision': availability['revision']}, token(merchant[1]))[0] == 200)
    status, cash_item = seed_item(f'/stores/{cash_store}/items', {'requestId': uid(), 'title': 'صنف نقدي',
        'unit': 'قطعة', 'priceMinor': 250, 'currency': 'YER', 'stockQty': 10, 'available': True}, token(merchant[1]))
    check('cash Store item created', status == 200)
    sql(f"""INSERT INTO finance.store_agreement_versions
      (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
      VALUES ('a2380000-0000-4000-8000-000000000002',{cash_store},'YER',400,'order_total','platform','cash',
        'truncate_minor',tstzrange(now()-interval '1 hour',now()+interval '1 day','[)'),'synthetic_preview');
      INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
        VALUES ('a2380000-0000-4000-8000-000000000002',1,gen_random_uuid());
      INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
        VALUES ('a2380000-0000-4000-8000-000000000002',1,3,gen_random_uuid());
      INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
        SELECT id,store_id,currency,effective,3,gen_random_uuid() FROM finance.store_agreement_versions
        WHERE id='a2380000-0000-4000-8000-000000000002';
      DO $$ DECLARE a bigint; clearing bigint; e bigint; BEGIN
        a:=finance.ensure_account('captain',4,'available','YER');
        clearing:=finance.ensure_account('platform',0,'clearing','YER');
        e:=finance.next_entry('fixture_captain_funding','topup',4,'YER',100);
        INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(e,clearing,-100),(e,a,100);
        UPDATE finance.accounts SET balance_minor=balance_minor-100 WHERE id=clearing;
        UPDATE finance.accounts SET balance_minor=balance_minor+100 WHERE id=a;
      END $$;""")
    check('cash Store advertises eligible checkout',
          get(f'/public/stores/{cash_store}/checkout-cash-availability?currency=YER')[1]['cashAvailable'])
    cash_oid, cash_step, cash_delivery = create_delivery(cash_store, cash_item['id'], cash=True)
    check('cash reservation uses funded and earned balances',
          sql(f"SELECT funded_minor::text||':'||earned_minor::text FROM finance.cod_source_allocations WHERE order_id={cash_oid}") == '100:150' and
          get(earnings, captain[1])[1]['balances'][0]['codReservedMinor'] == 150)
    check('cash pickup authorized', cash_step('authorize', 5) == cash_delivery(captain, 'pickup', 6) == 200)
    proof = get('/orders/deliveries', captain[1])[1][0]['handoffCode']
    check('cash delivery alone leaves earnings pending',
          cash_delivery(customer, 'receive', 7, handoffCode=proof) == 200 and
          any(p['orderId'] == cash_oid for p in get(earnings, captain[1])[1]['pending']) and
          sql(f"SELECT count(*) FROM finance.synthetic_captain_earnings WHERE order_id={cash_oid}") == '0')
    browser('pending', cash_oid)
    collect_path = f'/captain/deliveries/{cash_oid}/cod-collect'
    collect = lambda: call(url, collect_path, 'POST', {'requestId': collect_id}, token(captain[1]))
    collect_id = uid()
    check('foreign Customer cannot collect cash',
          call(url, collect_path, 'POST', {'requestId': collect_id}, token(customer[1]))[0] in (403, 404))
    status, receipt = collect()
    check('cash collection confirms captured pay and replays once',
          status == 200 and collect() == (200, receipt) and
          sql(f"SELECT count(*) FROM finance.synthetic_captain_earnings WHERE order_id={cash_oid}") == '1')
    final = get(earnings, captain[1])[1]
    check('cash consumes reservation and credits the second policy',
          final['balances'] == [{'currency': 'YER', 'confirmedMinor': 180, 'codReservedMinor': 0, 'availableMinor': 180}] and
          not final['pending'] and len(final['receipts']) == 2 and
          final['receipts'][0]['orderId'] == cash_oid and final['receipts'][0]['policyVersion'] == second['version'])
    check('Operator sees both receipts and foreign Captain access is denied',
          len(get(queue, operator[1])[1]) == 2 and get(queue, merchant[1])[0] == 403 and
          get(earnings, customer[1])[0] == 404)
    check('second Captain admitted for private exact-order lookup',
          call(url, '/operator/captains/3', 'PUT', {'active': True}, token(operator[1]))[0] == 200 and
          get(f'{earnings}/{cash_oid}', operator[1])[0] == 404 and
          get(f'{earnings}/{cash_oid}', captain[1])[0] == 200 and
          get(f'{queue}/{cash_oid}', operator[1])[0] == 200 and
          get(f'{queue}/{cash_oid}', ungranted[1])[0] == 403 and
          get(f'{earnings}/9007199254740991', captain[1])[0] == 404 and
          get(f'{queue}/9007199254740991', operator[1])[0] == 404)
    # The locked migration verifier owns historical schema upgrades. Reuse its
    # isolated pre-cutover assignment fixture pattern on the current schema,
    # so runtime qualification never pairs the current API with an old database.
    check('Customer wallet funded for legacy review fixture', credit_fixture(
          {'requestId': uid(), 'personId': 2, 'amountMinor': 500, 'currency': 'YER'}, token(operator[1]))[0] == 200)
    legacy_order, legacy_step, legacy_delivery = create_delivery(store, item['id'], claim=False)
    sql('ALTER TABLE fulfillment.events DISABLE TRIGGER capture_captain_pay_event')
    try:
        check('isolated legacy assignment fixture claimed',legacy_delivery(captain,'claim',4)==200)
        sql(f"UPDATE fulfillment.events SET recorded_at=(SELECT installed_at-interval '1 second' FROM finance.captain_pay_cutover) WHERE order_id={legacy_order} AND revision=5")
    finally:
        sql('ALTER TABLE fulfillment.events ENABLE TRIGGER capture_captain_pay_event')
    check('legacy assignment completes without inventing captured pay',
          legacy_step('authorize',5)==legacy_delivery(captain,'pickup',6)==200)
    proof=get('/orders/deliveries',captain[1])[1][0]['handoffCode']
    check('legacy Customer confirms delivery',legacy_delivery(customer,'receive',7,handoffCode=proof)==200)
    browser('lookups', cash_oid, legacy_order)
    browser('foreign', cash_oid)
    check('journal postings balance and each delivery has one earnings journal',
          sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0) bad") == '0' and
          sql(f"SELECT count(*) FROM finance.journal_entries WHERE reference_type='captain_earn' AND reference_id IN ({oid},{cash_oid})") == '2')
    legacy_path = '/operator/captain-legacy-pay'
    status, candidates = get(legacy_path, operator[1])
    check('pre-cutover completed assignment requires explicit review',
          status == 200 and len(candidates) == 1 and candidates[0]['orderId'] == legacy_order and
          candidates[0]['captainId'] == 4 and candidates[0]['stage'] == 'delivered' and
          sql(f"SELECT count(*) FROM finance.synthetic_captain_earnings WHERE order_id={legacy_order}") == '0')
    resolution = {'requestId': uid(), 'orderId': legacy_order,
                  'assignmentRevision': candidates[0]['assignmentRevision'],
                  'policyVersion': first['version'], 'reason': 'تمت مراجعة المهمة السابقة'}
    resolve = lambda body, session=operator[1]: call(url, legacy_path, 'POST', body, token(session))
    sql("INSERT INTO operators.operators(id,person_id,state) VALUES (4,4,'active'); "
        "INSERT INTO finance.synthetic_captain_pay_approvers(person_id) VALUES (4)")
    check('legacy resolution requires authorized Finance review and valid reason',
          get(legacy_path, ungranted[1])[0] == 403 and resolve(resolution, captain[1])[0] == 403 and
          resolve({**resolution, 'reason': ''})[0] == 400 and
          resolve({**resolution, 'policyVersion': 9007199254740991})[0] == 400)
    browser('self', legacy_order)
    sql("UPDATE finance.synthetic_captain_pay_approvers SET enabled=false WHERE person_id=4")
    browser('legacy', legacy_order, first['version'])
    request_id = sql(f"SELECT request_id FROM finance.legacy_captain_pay_resolutions WHERE order_id={legacy_order}")
    check('legacy browser saved one resolution', bool(request_id))
    resolution['requestId'] = request_id
    status, receipt = resolve(resolution)
    check('legacy resolution accrues once and replays without changing intent',
          status == 200 and receipt['orderId'] == legacy_order and
          resolve(resolution) == (200, receipt) and
          resolve({**resolution, 'reason': 'سبب مختلف'})[0] == 409 and
          get(legacy_path, operator[1]) == (200, []) and
          sql(f"SELECT count(*) FROM finance.journal_entries WHERE reference_type='captain_earn' AND reference_id={legacy_order}") == '1')
    check('resolved legacy earning is visible to its Captain',
          get(earnings, captain[1])[1]['balances'][0]['confirmedMinor'] == 330 and
          any(r['orderId'] == legacy_order for r in get(earnings, captain[1])[1]['receipts']))
    if os.environ.get('BTHWANI_POSTMAN'):
        root = pathlib.Path(os.environ['BTHWANI_WORKTREE'])
        run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),
                       root/'tests/journeys/contract/captain-legacy-pay', root/'backend/contracts/http/openapi.json',
                       {'baseUrl': url, 'tokenCaptain': captain[1], 'tokenOperator': operator[1],
                        'requestId': request_id, 'orderId': str(legacy_order),
                        'assignmentRevision': str(resolution['assignmentRevision']),
                        'policyVersion': str(first['version'])}, check)
    if os.environ.get('BTHWANI_POSTMAN'):
        root = pathlib.Path(os.environ['BTHWANI_WORKTREE'])
        run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),
                       root/'tests/journeys/contract/captain-earnings', root/'backend/contracts/http/openapi.json',
                       {'baseUrl': url, 'tokenCaptain': captain[1], 'tokenOperator': operator[1],
                        'tokenCustomer': customer[1], 'requestId': original['requestId'],
                        'orderId': str(cash_oid)}, check)
    else:
        print('NOT RUN optional Captain earnings Postman checks (BTHWANI_POSTMAN unset)', flush=True)
