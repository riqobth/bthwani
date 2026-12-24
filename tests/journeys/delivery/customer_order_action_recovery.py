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
    for _ in range(2):
        status, order = call(url, '/orders', 'POST', {
            'requestId': str(uuid.uuid4()), 'storeId': store_id, 'handoverMethod': 'pickup',
            'items': [{'itemId': item_id, 'quantity': 1}],
        }, token(customer[1]))
        check('Customer creates a pending recovery order', status == 200 and order['status'] == 'pending')
        orders.append(order['id'])
    subprocess.run([os.environ['BTHWANI_NODE'],
                    journeys / 'delivery/customer-order-action-recovery-browser.cjs'],
                   input=json.dumps([url, *customer[2:], *orders, *operator[2:]]),
                   text=True, timeout=120, check=True)
    paid, cancelled = orders
    for order_id in orders:
        status, order = call(url, f'/orders/{order_id}', headers=token(customer[1]))
        check('Customer can read the original cancelled order', status == 200 and order['status'] == 'cancelled')
        check('Stock reservation released once', sql(
            f"SELECT count(*) FROM inventory.movements WHERE order_id={order_id} AND kind='release'") == '1')
    check('Paid cancellation has one exact hold and release', sql(
        f"SELECT count(*)=2 AND count(DISTINCT reference_type)=2 AND min(amount_minor)=250 AND max(amount_minor)=250 "
        f"FROM finance.journal_entries WHERE reference_id={paid} AND reference_type IN ('order_hold','order_release')") == 't')
    check('Unpaid cancellation has no financial entries', sql(
        f"SELECT count(*) FROM finance.journal_entries WHERE reference_id={cancelled} AND reference_type IN ('order_hold','order_release')") == '0')
    check('Ledger remains balanced', sql(
        'SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0) bad') == '0')
