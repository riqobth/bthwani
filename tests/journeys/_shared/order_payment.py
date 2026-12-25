"""Authenticated order review and payment commands for isolated journeys."""
import re
import uuid


def reviewed_payment(call, url, order_id, request_id, headers):
    """Read as the Customer, then retain this exact command for any replay."""
    if not headers or not headers.get('X-Session-Token'):
        raise ValueError('Customer session required to review payment')
    if str(uuid.UUID(request_id)) != request_id or uuid.UUID(request_id).int == 0:
        raise ValueError('Canonical payment request ID required')
    status, order = call(url, f'/orders/{order_id}', headers=headers)
    if status != 200 or not isinstance(order, dict) or order.get('id') != order_id:
        raise AssertionError('Unable to read the Customer order for payment')
    revision, amount, currency = (order.get(k) for k in ('revision', 'totalMinor', 'currency'))
    if (not isinstance(revision, str) or not re.fullmatch(r'[1-9][0-9]{0,18}', revision)
            or int(revision) > 9223372036854775807 or type(amount) is not int
            or not 1 <= amount <= 9007199254740991 or not isinstance(currency, str)
            or not re.fullmatch(r'[A-Z]{3}', currency)):
        raise AssertionError('Order has no payable reviewed terms')
    return {'requestId': request_id, 'terms': {
        'revision': revision, 'totalMinor': amount, 'currency': currency
    }}


def pay_order(call, url, order_id, request_id, headers):
    """Submit a newly reviewed command using the same authenticated Customer."""
    command = reviewed_payment(call, url, order_id, request_id, headers)
    return call(url, f'/orders/{order_id}/pay', 'POST', command, headers)
