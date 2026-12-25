const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { productClient, ServiceError } = require(path.join(
  process.env.BTHWANI_CLIENT_TEST_OUTPUT, 'packages/api-client/src/index.js',
));

const origin = 'http://127.0.0.1:1';
const originalFetch = global.fetch;
const requestId = '11111111-1111-4111-8111-111111111111';
const failure = status => error => error instanceof ServiceError && error.status === status;

function setup() {
  return { api: productClient(origin, origin, 'web'), session: { mode: 'web' } };
}
function respond(value, status = 200) {
  const calls = [];
  global.fetch = async request => {
    calls.push(request);
    return Response.json(value, { status });
  };
  return calls;
}

test.afterEach(() => {
  global.fetch = originalFetch;
});

test('captainVehicleAssignmentContext parses valid response and rejects malformed', async () => {
  const { api, session } = setup();
  const calls = respond({
    active: false,
    revision: 1,
    selection: { vehicleId: 7, revision: 2 },
    identityRevision: 1,
  });
  const ctx = await api.captainVehicleAssignmentContext(session);
  assert.equal(ctx.active, false);
  assert.equal(ctx.selection.vehicleId, 7);
  assert.equal(new URL(calls[0].url).pathname, '/captain/vehicle-assignment-context');

  respond({ active: 'yes', revision: 1, selection: { vehicleId: null, revision: 0 }, identityRevision: null });
  await assert.rejects(() => api.captainVehicleAssignmentContext(session), failure(503));
});

test('submitCaptainAssignmentDocument enforces paired vehicleId and identityRevision', async () => {
  const { api, session } = setup();
  await assert.rejects(() => api.submitCaptainAssignmentDocument(session, {
    requestId,
    vehicleId: 7,
    identityRevision: null,
    type: 'vehicle_registration',
    number: 'REG-1',
    expiresOn: null,
    revision: 0,
  }), failure(400));

  const calls = respond({
    id: 1, captainPersonId: 3, vehicleId: 7, identityRevision: 1,
    type: 'vehicle_registration', number: 'REG-1', expiresOn: '2027-01-01',
    state: 'pending', reviewNote: null, revision: 1, updatedAt: '2026-12-24T10:00:00Z',
  });
  const doc = await api.submitCaptainAssignmentDocument(session, {
    requestId,
    vehicleId: 7,
    identityRevision: 1,
    type: 'vehicle_registration',
    number: 'REG-1',
    expiresOn: '2027-01-01',
    revision: 0,
  });
  assert.equal(doc.state, 'pending');
  assert.equal(new URL(calls[0].url).pathname, '/captain/vehicle-assignment-documents');
});

test('reviewAssignmentDocument rejects missing note on rejected decision', async () => {
  const { api, session } = setup();
  await assert.rejects(() => api.reviewAssignmentDocument(session, 5, {
    requestId, revision: 1, decision: 'rejected', note: '   ',
  }), failure(400));
});

test('vehicle service policy and activation endpoints validate service and revision', async () => {
  const { api, session } = setup();
  await assert.rejects(() => api.captainVehicleServicePolicy(session, 'invalid'), failure(400));
  respond({ service: 'store', version: 1, policy: { vehicleTypes: ['car'], documents: [], timeZone: 'UTC' }, publishedAt: '2026-12-24T10:00:00Z' });
  const policy = await api.captainVehicleServicePolicy(session, 'store');
  assert.equal(policy.version, 1);
  respond({ service: 'shopping', version: 0, policy: null, publishedAt: null });
  const shopping = await api.operatorVehicleServicePolicy(session, 'shopping');
  assert.equal(shopping.service, 'shopping');
  assert.equal(shopping.policy, null);
  respond({ service: 'store', version: 1, policy: { vehicleTypes: ['car'], documents: [], timeZone: 'UTC' }, publishedAt: '2026-12-24T10:00:00Z' });
  await assert.rejects(() => api.captainVehicleServicePolicy(session, 'shopping'), failure(503));
  respond({ service: 'shopping', version: 1, policy: { vehicleTypes: ['car'], documents: [
    { type: 'vehicle_registration', expiry: 'inclusive' },
  ], timeZone: 'UTC' }, publishedAt: '2026-12-24T10:00:00Z' });
  const published = await api.publishVehicleServicePolicy(session, 'shopping', {
    requestId, version: 0, policy: { vehicleTypes: ['car'], documents: [
      { type: 'vehicle_registration', expiry: 'inclusive' },
    ], timeZone: 'UTC' },
  });
  assert.deepEqual(published.policy.documents, [{ type: 'vehicle_registration', expiry: 'inclusive' }]);
  respond({ service: 'shopping', version: 1, policy: {
    vehicleTypes: ['car'], documents: [{ type: null, expiry: 'inclusive' }], timeZone: 'UTC',
  }, publishedAt: '2026-12-24T10:00:00Z' });
  await assert.rejects(() => api.operatorVehicleServicePolicy(session, 'shopping'), failure(503));
  respond({ service: 'shopping', version: 1, policy: null, publishedAt: null });
  await assert.rejects(() => api.operatorVehicleServicePolicy(session, 'shopping'), failure(503));

  await assert.rejects(() => api.activateVehicleAssignment(session, { requestId, revision: 0 }), failure(400));
  respond({ active: true, revision: 2 });
  const act = await api.activateVehicleAssignment(session, { requestId, revision: 1 });
  assert.equal(act.active, true);
});
