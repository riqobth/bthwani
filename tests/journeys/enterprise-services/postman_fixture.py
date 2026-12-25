"""Create disposable, synthetic service records for the local Postman collection."""
import base64
import datetime
import uuid

from postman_evidence import run_collection


def qualify_enterprise_postman(root, postman, url, customer, other, operator, call, token, check):
    uid = lambda: str(uuid.uuid4())
    policy = {
        'code': 'postman_service', 'revision': 0, 'name': 'خدمة اختبار Postman',
        'active': True, 'requiresLocations': False, 'requiredDocumentKinds': ['permit'],
        'quoteTerms': 'شروط عرض الاختبار', 'cancellationTerms': 'شروط إلغاء الاختبار',
    }
    base = '/logistics/service-requests'
    def send(path, method, body, actor):
        return call(url, path, method, body, {**token(actor), 'X-BTHWANI-Service-Projection': '2'})

    status, published = send('/operator/logistics/service-policies', 'PUT', policy, operator)
    check('Postman synthetic service policy published', status == 200 and published['revision'] == 1)
    intent = {'requestId': uid(), 'policyCode': policy['code'], 'policyRevision': 1,
              'description': 'طلب اختبار Postman'}
    status, request = send(base, 'POST', intent, customer)
    check('Postman synthetic service request created', status == 200 and request['revision'] == 1)
    pdf = base64.b64encode(b'%PDF-1.7 synthetic document %%EOF').decode()
    upload = {'revision': 1, 'requestId': uid(), 'kind': 'permit', 'base64': pdf}
    status, uploaded = send(base + '/' + str(request['id']) + '/documents', 'POST', upload, customer)
    check('Postman synthetic private document uploaded',
          status == 200 and uploaded['revision'] == 2 and len(uploaded['documents']) == 1)
    status, cancel = send(base, 'POST', {**intent, 'requestId': uid()}, customer)
    check('Postman synthetic cancellation request created', status == 200 and cancel['revision'] == 1)
    status, correspondence = send(base, 'POST', {**intent, 'requestId': uid()}, customer)
    check('Postman synthetic correspondence request created', status == 200 and correspondence['revision'] == 1)
    fixture = {
        'baseUrl': url, 'tokenCustomer': customer, 'tokenOther': other, 'tokenOperator': operator,
        'requestId': intent['requestId'], 'requestIdPath': str(request['id']),
        'documentId': str(uploaded['documents'][0]['id']), 'cancelId': str(cancel['id']),
        'uploadId': upload['requestId'], 'pdf': pdf, 'quoteId': uid(),
        'executionStartId': uid(), 'executionCompleteId': uid(),
        'correspondenceId': str(correspondence['id']), 'correspondenceKey': uid(), 'correspondenceNewKey': uid(),
        'expiresAt': (datetime.datetime.now(datetime.timezone.utc) +
                      datetime.timedelta(hours=1)).isoformat(),
    }
    run_collection(postman, root/'tests/journeys/contract/enterprise-services',
                   root/'backend/contracts/http/openapi.json', fixture, check)
