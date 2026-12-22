"""Real isolated checkout, settlement and Customer qualification evidence."""
import hashlib
import os
from pathlib import Path
import json
import subprocess
import sys
import uuid


def verify_order_qualification(url, origin, merchant, customer, operator, foreign, unmapped,
                               store_id, item_id, call, sql, check, token, journeys, root):
    path = '/me/order-qualification'
    def read(account, count, review):
        return call(url, path, headers=token(account[1])) == (200, {
            'verifiedSuccessfulOrderCount': count, 'requiresReview': review
        })
    check('qualification requires a session', call(url, path)[0] == 401)
    check('unmapped identity cannot read qualification', call(url, path, headers=token(unmapped[1]))[0] == 403)
    wrong_scope = hashlib.sha256(('merchant-draft:' + merchant[0]).encode()).hexdigest()
    check('foreign account scope is rejected', call(url, path, headers={
        **token(customer[1]), 'X-Merchant-Context': wrong_scope
    })[0] == 403)
    check('both Customers begin with zero verified orders', read(customer, 0, False) and read(foreign, 0, False))
    check('synthetic Store commission captured', call(url, f'/operator/stores/{store_id}/commission',
        'PUT', {'commissionBps': 0}, token(operator[1]))[0] == 200)
    for person, amount in ((2, 750), (4, 250)):
        check('synthetic wallet funded', call(url, '/operator/wallets/credit', 'POST',
            {'requestId': str(uuid.uuid4()), 'personId': person, 'amountMinor': amount, 'currency': 'YER'},
            token(operator[1]))[0] == 200)

    def complete(account, prior_count, prior_review):
        request = {'requestId': str(uuid.uuid4()), 'storeId': store_id, 'handoverMethod': 'pickup',
                   'items': [{'itemId': item_id, 'quantity': 1}]}
        status, order = call(url, '/orders', 'POST', request, token(account[1]))
        check('Customer creates synthetic pickup', status == 200)
        oid = order['id']
        check('pending order does not count', read(account, prior_count, prior_review))
        check('Customer pays the original order', call(url, f'/orders/{oid}/pay', 'POST',
            {'requestId': str(uuid.uuid4())}, token(account[1]))[0] == 200)
        for action, revision in (('accept', '1'), ('mark_ready', '2'), ('complete', '3')):
            check('Merchant ' + action, call(url, f'/stores/{store_id}/orders/{oid}/transition',
                'POST', {'action': action, 'revision': revision}, token(merchant[1]))[0] == 200)
        check('completed but unsettled evidence requires review', read(account, prior_count, True))
        return oid

    def settle(oid):
        status, receipt = call(url, f'/operator/orders/{oid}/settle', 'POST', headers=token(operator[1]))
        check('Operator settles original order', status == 200 and receipt['referenceId'] == oid)
        check('settlement replay retains original receipt',
              call(url, f'/operator/orders/{oid}/settle', 'POST', headers=token(operator[1])) == (200, receipt))

    for count in range(3):
        oid = complete(customer, count, False)
        check('foreign Customer cannot observe pending evidence', read(foreign, 0, False))
        settle(oid)
        check('settled order advances exactly once', read(customer, count + 1, False))
    foreign_order = complete(foreign, 0, False)
    check('qualified Customer remains isolated from foreign review', read(customer, 3, False))
    check('foreign Customer sees only its own review', read(foreign, 0, True))
    before = sql("SELECT count(*) FROM finance.journal_entries")
    for _ in range(2):
        check('repeated progress reads preserve evidence', read(customer, 3, False) and read(foreign, 0, True))
    check('progress reads never create ledger entries', before == sql("SELECT count(*) FROM finance.journal_entries"))

    if os.environ.get('BTHWANI_BROWSER') != '1':
        raise RuntimeError('customer-order-qualification requires BTHWANI_BROWSER=1')
    subprocess.run([os.environ['BTHWANI_NODE'], journeys / 'support/order-qualification-browser.cjs'],
        input=json.dumps([origin, customer[2:], foreign[2:]]), text=True, timeout=110, check=True)
    check('actual Customer account progress and review browser journey', True)

    postman = os.environ.get('BTHWANI_POSTMAN')
    if not postman:
        raise RuntimeError('customer-order-qualification requires the qualified BTHWANI_POSTMAN executable')
    sys.path.insert(0, str(journeys / 'merchant-store-access/qualification'))
    from postman_evidence import run_collection
    # Local assertions only. Do not emit optional external evidence artifacts.
    evidence = os.environ.pop('BTHWANI_POSTMAN_EVIDENCE_DIR', None)
    try:
        run_collection(Path(postman).resolve(), journeys / 'contract/order-qualification',
            root / 'backend/contracts/http/openapi.json',
            {'baseUrl': url, 'tokenQualified': customer[1], 'tokenReview': foreign[1]}, check)
    finally:
        if evidence is not None:
            os.environ['BTHWANI_POSTMAN_EVIDENCE_DIR'] = evidence
    settle(foreign_order)
    check('foreign settlement updates only its own qualification', read(foreign, 1, False) and read(customer, 3, False))
