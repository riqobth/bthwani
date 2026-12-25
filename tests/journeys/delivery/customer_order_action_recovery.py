"""Disposable Customer payment and cancellation recovery qualification."""
import json
import os
import subprocess
import uuid


def verify(url, customer, operator, store_id, item_id, call, sql, check, token, credit_fixture, journeys):
    check('synthetic Customer wallet funded', credit_fixture({
        'requestId': str(uuid.uuid4()), 'personId': 2, 'amountMinor': 1000, 'currency': 'YER',
    }, token(operator[1]))[0] == 200)
    orders = []
    for quantity in (1, 1, 1, 1, 4, 1):
        status, order = call(url, '/orders', 'POST', {
            'requestId': str(uuid.uuid4()), 'storeId': store_id, 'handoverMethod': 'pickup',
            'items': [{'itemId': item_id, 'quantity': quantity}],
        }, token(customer[1]))
        check('Customer creates a pending recovery order', status == 200 and order['status'] == 'pending')
        orders.append(order['id'])
    paid, cancelled, legacy, changed, insufficient, race = orders
    request_id = str(uuid.uuid4())
    terms = {'revision': '1', 'totalMinor': 250, 'currency': 'YER'}
    status, _ = call(url, f'/orders/{changed}/pay', 'POST', {
        'requestId': request_id, 'terms': {**terms, 'revision': '2'},
    }, token(customer[1]))
    check('Changed reviewed revision is rejected before debit', status == 409)
    status, _ = call(url, f'/orders/{changed}/pay', 'POST', {
        'requestId': request_id, 'terms': {'revision': '1', 'totalMinor': 250},
    }, token(customer[1]))
    check('Partial payment terms are rejected', status == 400)
    status, _ = call(url, f'/orders/{changed}/pay', 'POST', {'requestId': request_id}, token(customer[1]))
    check('Legacy client cannot create an unreviewed hold', status == 409)
    # Simulate a pre-upgrade hold with no recorded request identity.
    check('Historical hold seeded without a request binding', int(sql(
        f"SELECT finance.hold_order_payment('{customer[0]}',{legacy},gen_random_uuid())")) > 0)
    status, attempt = call(url, f'/orders/{legacy}/payment-attempts/{request_id}', headers=token(customer[1]))
    check('Historical hold is not assigned an invented request identity', status == 200 and attempt['state'] == 'absent')
    check('Other Customer cannot read the payment attempt', call(
        url, f'/orders/{legacy}/payment-attempts/{request_id}', headers=token(operator[1]))[0] == 404)
    check('Legacy read can return its existing hold', call(
        url, f'/orders/{legacy}/pay', 'POST', {'requestId': request_id}, token(customer[1]))[0] == 200)
    subprocess.run([os.environ['BTHWANI_NODE'],
                    journeys / 'delivery/customer-order-action-recovery-browser.cjs'],
                   input=json.dumps([url, *customer[2:], paid, cancelled, *operator[2:], legacy, changed, insufficient, race]),
                   text=True, timeout=180, check=True)
    for order_id in (paid, cancelled):
        status, order = call(url, f'/orders/{order_id}', headers=token(customer[1]))
        check('Customer can read the original cancelled order', status == 200 and order['status'] == 'cancelled')
        check('Stock reservation released once', sql(
            f"SELECT count(*) FROM inventory.movements WHERE order_id={order_id} AND kind='release'") == '1')
    check('Paid cancellation has one exact hold and release', sql(
        f"SELECT count(*)=2 AND count(DISTINCT reference_type)=2 AND min(amount_minor)=250 AND max(amount_minor)=250 "
        f"FROM finance.journal_entries WHERE reference_id={paid} AND reference_type IN ('order_hold','order_release')") == 't')
    check('Unpaid cancellation has no financial entries', sql(
        f"SELECT count(*) FROM finance.journal_entries WHERE reference_id={cancelled} AND reference_type IN ('order_hold','order_release')") == '0')
    check('Legacy hold remains singular and unbound', sql(
        f"SELECT count(*) FROM finance.journal_entries WHERE reference_id={legacy} AND reference_type='order_hold'") == '1' and sql(
        f'SELECT count(*) FROM finance.order_payment_attempts WHERE order_id={legacy}') == '0')
    check('Changed terms review creates no hold', sql(
        f"SELECT count(*) FROM finance.journal_entries WHERE reference_id={changed} AND reference_type='order_hold'") == '0')
    for order_id in (insufficient, race):
        status, order = call(url, f'/orders/{order_id}', headers=token(customer[1]))
        check('Explicit cancellation remains durable after response loss', status == 200 and order['status'] == 'cancelled')
        check('Cancellation releases stock once', sql(
            f"SELECT count(*) FROM inventory.movements WHERE order_id={order_id} AND kind='release'") == '1')
    check('Insufficient payment cancellation creates no hold', sql(
        f"SELECT count(*) FROM finance.journal_entries WHERE reference_id={insufficient} AND reference_type='order_hold'") == '0')
    check('Late payment is released exactly once by cancellation', sql(
        f"SELECT count(*)=2 AND count(DISTINCT reference_type)=2 AND min(amount_minor)=250 AND max(amount_minor)=250 "
        f"FROM finance.journal_entries WHERE reference_id={race} AND reference_type IN ('order_hold','order_release')") == 't')
    check('Ledger remains balanced', sql(
        'SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0) bad') == '0')
    if os.environ.get('BTHWANI_POSTMAN'):
        from pathlib import Path
        import sys
        sys.path.insert(0, str(journeys / 'merchant-store-access/qualification'))
        from postman_evidence import run_collection
        run_collection(Path(os.environ['BTHWANI_POSTMAN']).resolve(),
                       journeys / 'contract/order-payment-terms',
                       journeys.parents[1] / 'backend/contracts/http/openapi.json',
                       {'baseUrl': url, 'tokenCustomer': customer[1], 'tokenOther': operator[1],
                        'orderId': str(changed), 'requestId': str(uuid.uuid4())}, check)
        check('Postman payment replay creates one bound hold', sql(
            f"SELECT count(*) FROM finance.order_payment_attempts WHERE order_id={changed}") == '1' and sql(
            f"SELECT count(*) FROM finance.journal_entries WHERE reference_id={changed} AND reference_type='order_hold'") == '1')
