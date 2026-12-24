"""Isolated HTTP evidence for enterprise request ownership and recovery."""
import base64
import concurrent.futures
import datetime
import urllib.error
import urllib.request
import uuid


def verify_enterprise_services(url, customer, other, operator, call, token, check):
    base = '/logistics/service-requests'
    ops = '/operator/logistics/service-requests'
    policies = '/operator/logistics/service-policies'
    uid = lambda: str(uuid.uuid4())
    policy = {
        'code': 'contract_service', 'revision': 0, 'name': 'خدمة اختبار العقد',
        'active': True, 'requiresLocations': False, 'requiredDocumentKinds': ['permit'],
        'quoteTerms': 'شروط عرض اختبار', 'cancellationTerms': 'شروط إلغاء اختبار',
    }

    def send(path, method, body, actor):
        return call(url, path, method, body, token(actor))

    def read(path, actor):
        return call(url, path, headers=token(actor))

    def parallel(fn, values):
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            return list(pool.map(fn, values))

    def document(path, actor):
        req = urllib.request.Request(url + path, headers=token(actor))
        try:
            with urllib.request.urlopen(req, timeout=6) as response:
                return response.status, response.headers, response.read()
        except urllib.error.HTTPError as error:
            return error.code, error.headers, b''

    status, published = send(policies, 'PUT', policy, operator)
    check('enterprise policy requires Operator and is versioned', status == 200 and
          published['revision'] == 1 and send(policies, 'PUT', policy, customer)[0] == 403)
    check('enterprise policy retry and conflicting revision',
          send(policies, 'PUT', policy, operator) == (200, published) and
          send(policies, 'PUT', {**policy, 'name': 'تغيير'}, operator)[0] == 409)
    visible = read('/logistics/service-policies', customer)
    check('enterprise active policy is available in bounded pages',
          visible[0] == 200 and published in visible[1]['items'] and
          len(visible[1]['items']) <= 50 and isinstance(visible[1]['more'], bool))
    check('enterprise policy cursors reject malformed and repeated values',
          read('/logistics/service-policies?after=!', customer)[0] == 400 and
          read('/logistics/service-policies?after=aa&after=bb', customer)[0] == 400)

    intent = {'requestId': uid(), 'policyCode': policy['code'], 'policyRevision': 1,
              'description': 'وصف خاص للاختبار'}
    creates = parallel(lambda body: send(base, 'POST', body, customer), [intent] * 4)
    check('concurrent enterprise creation returns one commitment',
          all(result == creates[0] for result in creates) and creates[0][0] == 200)
    request = creates[0][1]
    rid = request['id']
    path, op_path = f'{base}/{rid}', f'{ops}/{rid}'
    check('enterprise creation binds its key and customer',
          send(base, 'POST', {**intent, 'description': 'تغيير'}, customer)[0] == 409 and
          read(f"{base}/by-request/{intent['requestId']}", customer) == (200, request) and
          read(f"{base}/by-request/{intent['requestId']}", other)[0] == 404 and
          read(path, other)[0] == 404 and read(op_path, customer)[0] == 403)
    check('enterprise quote requires documents and Operator authorization',
          send(op_path + '/quote', 'POST', {'revision': 1, 'requestId': uid(), 'amountMinor': 100,
               'currency': 'YER', 'scope': 'نطاق', 'expiresAt': '2099-01-01T00:00:00Z'}, operator)[0] == 409)

    pdf = b'%PDF-1.7 synthetic document %%EOF'
    upload = {'revision': 1, 'requestId': uid(), 'kind': 'permit',
              'base64': base64.b64encode(pdf).decode()}
    uploads = parallel(lambda body: send(path + '/documents', 'POST', body, customer), [upload] * 4)
    check('concurrent enterprise document upload is idempotent',
          all(result == uploads[0] for result in uploads) and uploads[0][0] == 200 and
          len(uploads[0][1]['documents']) == 1)
    request = uploads[0][1]
    doc_id = request['documents'][0]['id']
    check('enterprise document is private to owner and Operator',
          document(f'{path}/documents/{doc_id}', customer)[2] == pdf and
          document(f'{op_path}/documents/{doc_id}', operator)[2] == pdf and
          document(f'{path}/documents/{doc_id}', other)[0] == 404 and
          document(f'{op_path}/documents/{doc_id}', customer)[0] == 403)
    check('enterprise document key rejects a changed file',
          send(path + '/documents', 'POST', {**upload, 'base64': base64.b64encode(
              b'%PDF-1.7 changed synthetic %%EOF').decode()}, customer)[0] == 409)

    expiry = (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=1)).isoformat()
    quote = {'revision': request['revision'], 'requestId': uid(), 'amountMinor': 1250,
             'currency': 'YER', 'scope': 'نطاق عرض الاختبار', 'expiresAt': expiry}
    quotes = parallel(lambda body: send(op_path + '/quote', 'POST', body, operator), [quote] * 4)
    check('concurrent enterprise quotes bind one exact offer',
          all(result == quotes[0] for result in quotes) and quotes[0][0] == 200)
    quoted = quotes[0][1]
    check('enterprise quote cannot change under its key or be accepted by another customer',
          send(op_path + '/quote', 'POST', {**quote, 'amountMinor': 1}, operator)[0] == 409 and
          send(path + '/accept-quote', 'POST', {'revision': quoted['revision']}, other)[0] == 404)
    replacement = {**quote, 'revision': quoted['revision'], 'requestId': uid(), 'amountMinor': 1500}
    status, revised = send(op_path + '/quote', 'POST', replacement, operator)
    check('enterprise superseded quote cannot be accepted', status == 200 and
          send(path + '/accept-quote', 'POST', {'revision': quoted['revision']}, customer)[0] == 409)
    acceptance = {'revision': revised['revision']}
    accepted = parallel(lambda body: send(path + '/accept-quote', 'POST', body, customer), [acceptance] * 4)
    check('enterprise acceptance replays and survives readback',
          all(result == accepted[0] for result in accepted) and accepted[0][0] == 200 and
          accepted[0][1]['status'] == 'accepted' and
          accepted[0][1]['acceptedQuoteRevision'] == revised['revision'] and read(path, customer) == accepted[0])
    check('accepted enterprise requests cannot be cancelled without a separate authority',
          send(path + '/cancel', 'POST', {'revision': accepted[0][1]['revision']}, customer)[0] == 409)
    disabled = {**policy, 'revision': 1, 'active': False}
    check('policy deactivation preserves historical commitments',
          send(policies, 'PUT', disabled, operator)[0] == 200 and
          send(base, 'POST', intent, customer) == accepted[0] and
          send(base, 'POST', {**intent, 'requestId': uid()}, customer)[0] == 409 and
          read(path, customer)[1]['policy']['active'])
