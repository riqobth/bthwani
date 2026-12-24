"""Isolated HTTP evidence for enterprise request ownership and recovery."""
import base64
import concurrent.futures
import datetime
import urllib.error
import urllib.request
import uuid


def verify_enterprise_services(url, customer, other, operator, call, token, check, sql):
    base = '/logistics/service-requests'
    ops = '/operator/logistics/service-requests'
    policies = '/operator/logistics/service-policies'
    uid = lambda: str(uuid.uuid4())
    def projected(actor):
        return {**token(actor), 'X-BTHWANI-Service-Projection': '2'}
    policy = {
        'code': 'contract_service', 'revision': 0, 'name': 'خدمة اختبار العقد',
        'active': True, 'requiresLocations': False, 'requiredDocumentKinds': ['permit'],
        'quoteTerms': 'شروط عرض اختبار', 'cancellationTerms': 'شروط إلغاء اختبار',
    }

    def send(path, method, body, actor):
        return call(url, path, method, body, projected(actor))

    def read(path, actor):
        return call(url, path, headers=projected(actor))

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

    # These authorities must remain untouched by execution recording.
    effects_query = """SELECT json_build_array(
      (SELECT count(*) FROM finance.journal_entries), (SELECT count(*) FROM finance.postings),
      (SELECT count(*) FROM fulfillment.deliveries), (SELECT count(*) FROM fulfillment.events),
      (SELECT count(*) FROM logistics.parcel_requests), (SELECT count(*) FROM mobility.rides),
      (SELECT count(*) FROM support.notifications), (SELECT count(*) FROM notifications.order_push_queue))"""
    effects_before = sql(effects_query)
    committed = accepted[0][1]
    correspondence = path + '/correspondence/messages'
    op_correspondence = op_path + '/correspondence/messages'
    message = {'requestId': uid(), 'body': 'رسالة خاصة للطلب'}
    check('correspondence is restricted to the request owner and active Operator',
          read(correspondence, other)[0] == 404 and read(op_correspondence, customer)[0] == 403 and
          send(correspondence, 'POST', message, other)[0] == 404 and
          send(op_correspondence, 'POST', message, customer)[0] == 403 and
          call(url, correspondence)[0] == 401)
    check('correspondence rejects invalid content and cursors',
          send(correspondence, 'POST', {**message, 'body': 'x' * 1001}, customer)[0] == 400 and
          send(correspondence, 'POST', {**message, 'requestId': '00000000-0000-0000-0000-000000000000'}, customer)[0] == 400 and
          read(correspondence + '?before=0', customer)[0] == 400 and
          read(correspondence + '?before=1&before=2', customer)[0] == 400)
    messages = parallel(lambda body: send(correspondence, 'POST', body, customer), [message] * 4)
    check('concurrent correspondence retries bind one private message',
          all(result == messages[0] for result in messages) and messages[0][0] == 200 and
          set(messages[0][1]) == {'id', 'serviceRequestId', 'role', 'body', 'sentAt'} and
          messages[0][1]['serviceRequestId'] == rid and messages[0][1]['role'] == 'customer' and
          messages[0][1]['body'] == message['body'])
    check('correspondence replay rejects changed text and Operator role is separate',
          send(correspondence, 'POST', {**message, 'body': 'تغيير'}, customer)[0] == 409 and
          send(op_correspondence, 'POST', message, operator)[1]['role'] == 'operator')
    extra = parallel(lambda n: send(correspondence, 'POST',
                     {'requestId': uid(), 'body': f'رسالة {n}'}, customer), range(49))
    page = read(correspondence, customer)[1]
    older = read(correspondence + '?before=' + str(page['items'][-1]['id']), customer)[1]
    check('correspondence pages are bounded, descending and exclusive',
          all(status == 200 for status, _ in extra) and len(page['items']) == 50 and page['more'] and
          len(older['items']) == 1 and not older['more'] and
          all(a['id'] > b['id'] for a, b in zip(page['items'] + older['items'], (page['items'] + older['items'])[1:])) and
          read(op_correspondence, operator)[1] == page)
    execute = op_path + '/execution'
    start = {'commandId': uid(), 'revision': committed['revision'], 'action': 'start'}
    check('execution rejects unauthorized actors and invalid commands',
          send(execute, 'POST', start, customer)[0] == 403 and
          send(execute, 'POST', {**start, 'commandId': '00000000-0000-0000-0000-000000000000'}, operator)[0] == 400 and
          send(execute, 'POST', {**start, 'action': 'complete'}, operator)[0] == 409 and
          send(execute, 'POST', {**start, 'revision': start['revision'] - 1}, operator)[0] == 409)
    starts = parallel(lambda body: send(execute, 'POST', body, operator), [start] * 4)
    running = starts[0][1]
    check('execution concurrent retries record one start with the accepted quote',
          all(result == starts[0] for result in starts) and starts[0][0] == 200 and
          running['request']['status'] == 'in_progress' and
          running['event']['revision'] == committed['revision'] + 1 and
          running['request']['quote'] == committed['quote'] and
          running['request']['documents'] == committed['documents'])
    check('execution command cannot change intent and a new stale command conflicts',
          send(execute, 'POST', {**start, 'action': 'complete'}, operator)[0] == 409 and
          send(execute, 'POST', {**start, 'commandId': uid()}, operator)[0] == 409 and
          read(path, other)[0] == 404)
    complete = {'commandId': uid(), 'revision': running['request']['revision'], 'action': 'complete'}
    completions = parallel(lambda body: send(execute, 'POST', body, operator),
                           [{**complete, 'commandId': uid()} for _ in range(4)])
    successful = [result[1] for result in completions if result[0] == 200]
    check('competing completion commands commit one transition',
          len(successful) == 1 and sorted(result[0] for result in completions) == [200, 409, 409, 409] and
          successful[0]['request']['status'] == 'completed')
    finished = successful[0]['request']
    check('closed correspondence remains readable and permits only identical authorized replay',
          send(correspondence, 'POST', message, customer) == messages[0] and
          send(correspondence, 'POST', {**message, 'requestId': uid()}, customer)[0] == 409 and
          send(op_correspondence, 'POST', {**message, 'requestId': uid()}, operator)[0] == 409 and
          read(correspondence, customer)[0] == 200 and read(correspondence, other)[0] == 404)
    check('lost start response replays original event with current authorized request',
          send(execute, 'POST', start, operator) == (200, {'request': finished, 'event': running['event']}) and
          read(path, customer) == (200, finished) and
          send(path + '/accept-quote', 'POST', acceptance, customer) == (200, finished) and
          finished['acceptedQuoteRevision'] == committed['acceptedQuoteRevision'] and
          finished['executionStartedAt'] == running['event']['occurredAt'] and
          finished['executionCompletedAt'] == successful[0]['event']['occurredAt'] and
          set(running['event']) == {'action', 'revision', 'acceptedQuoteRevision', 'occurredAt'})
    check('execution creates no ledger, dispatch or notification records', sql(effects_query) == effects_before)
    legacy = call(url, path, headers=token(customer))
    check('legacy service clients retain the original exact projection after execution',
          legacy[0] == 200 and legacy[1]['status'] == 'accepted' and
          set(legacy[1]) == set(finished) - {'executionStartedAt', 'executionCompletedAt'} and
          legacy[1]['acceptedQuoteRevision'] == finished['acceptedQuoteRevision'] and
          legacy[1]['quote'] == finished['quote'])
    invalid = {**token(operator), 'X-BTHWANI-Service-Projection': '3'}
    check('invalid projection is rejected before a quote write',
          call(url, op_path + '/quote', 'POST', quote, invalid)[0] == 400 and read(path, customer)[1] == finished)
