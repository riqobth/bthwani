const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { productClient, ServiceError } = require(path.join(
  process.env.BTHWANI_CLIENT_TEST_OUTPUT, 'packages/api-client/src/index.js',
));
const origin = 'http://127.0.0.1:1';
const originalFetch = global.fetch;
const requestId = '11111111-1111-4111-8111-111111111111';
const fields = { requestId, vehicleType: 'car', plateNumber: 'ABC-12', makeModel: 'Example', color: 'Blue' };
const update = { ...fields, revision: 1 };
const select = { requestId, vehicleId: 7, selectionRevision: 0 };
const review = { requestId, revision: 1, decision: 'verified', note: '', identityNamespace: 'authority', identityReference: 'ABC123' };
const duplicate = { ...review, decision: 'duplicate', note: 'Already registered', canonicalVehicleId: 19 };
const rejected = { requestId, revision: 1, decision: 'rejected', note: 'Evidence invalid' };
const failure = status => error => error instanceof ServiceError && error.status === status;
const fixture = () => ({
  id: 7, captainPersonId: 3, revision: 1, identityRevision: 1,
  vehicleType: 'car', plateNumber: 'ABC-12', makeModel: 'Example', color: 'Blue',
  verificationState: 'pending', reviewNote: null, canonicalVehicleId: null,
  createdAt: '2026-12-24T09:00:00Z', updatedAt: '2026-12-24T09:00:00Z',
});
const page = (items = []) => ({ items, more: false, selection: { vehicleId: null, revision: 0 } });
function setup(mode) {
  const session = mode === 'native' ? { mode, token: 'synthetic-session' } : { mode };
  return { api: productClient(origin, origin, mode), session };
}
function respond(value, status = 200) {
  const calls = [];
  global.fetch = async request => {
    calls.push(request);
    return Response.json(value, { status });
  };
  return calls;
}
function checkTransport(request, mode, method, pathname) {
  assert.equal(request.method, method);
  assert.equal(new URL(request.url).pathname, pathname);
  assert.equal(request.credentials, mode === 'native' ? 'omit' : 'same-origin');
  assert.equal(request.redirect, 'error');
  assert.equal(request.headers.get('X-Session-Token'), mode === 'native' ? 'synthetic-session' : null);
}

test('registry reads validate scope, ordering, cursors and nullable fields in both modes', async () => {
  try {
    for (const mode of ['browser', 'native']) {
      const { api, session } = setup(mode);
      const one = fixture(), two = { ...fixture(), id: 6 };
      let calls = respond(page([one, two]));
      assert.deepEqual(await api.captainVehicleRegistry(session, 8), page([one, two]));
      checkTransport(calls[0], mode, 'GET', '/captain/vehicle-registry');
      assert.equal(new URL(calls[0].url).searchParams.get('before'), '8');
      calls = respond({ items: [one, { ...two, captainPersonId: 4 }], more: false });
      assert.equal((await api.operatorVehicleRegistry(session)).items.length, 2);
      checkTransport(calls[0], mode, 'GET', '/operator/fleet/vehicle-registry');
      calls = respond(page());
      for (const cursor of [0, -1, 1.5, NaN, Infinity, Number.MAX_SAFE_INTEGER + 1]) {
        await assert.rejects(api.captainVehicleRegistry(session, cursor), failure(400));
        await assert.rejects(api.operatorVehicleRegistry(session, cursor), failure(400));
      }
      assert.equal(calls.length, 0);
      for (const value of [
        null, {}, { ...page(), extra: true }, { ...page(), items: null },
        { ...page(), more: true }, { ...page(), selection: { revision: 0 } },
        { ...page(), selection: { vehicleId: 7, revision: 0 } },
        page([{ ...one, id: 8 }]), page([two, one]), page([one, one]),
        page([one, { ...two, captainPersonId: 4 }]),
        page([{ ...one, identityRevision: 2 }]), page([{ ...one, captainPersonId: 0 }]),
        page([{ ...one, canonicalVehicleId: 19, verificationState: 'duplicate', reviewNote: 'Duplicate' }]),
        page([{ ...one, reviewNote: undefined }]), page([{ ...one, identityReference: 'private' }]),
        page([{ ...one, createdAt: 'invalid' }]),
      ]) {
        respond(value);
        await assert.rejects(api.captainVehicleRegistry(session, 8), failure(503));
      }
      // A selected vehicle can be on a different page, and clearing it retains a revision.
      for (const selection of [{ vehicleId: 99, revision: 2 }, { vehicleId: null, revision: 3 }]) {
        const value = { ...page([one]), selection };
        respond(value);
        assert.deepEqual(await api.captainVehicleRegistry(session, 8), value);
      }
      for (const value of [
        { items: [{ ...one, verificationState: 'duplicate', reviewNote: 'Duplicate', canonicalVehicleId: null }], more: false },
        { items: [{ ...one, verificationState: 'duplicate', reviewNote: 'Duplicate', canonicalVehicleId: 7 }], more: false },
        { items: [{ ...one, verificationState: 'verified', canonicalVehicleId: 19 }], more: false },
        { items: [], more: false, selection: { vehicleId: null, revision: 0 } },
      ]) {
        respond(value);
        await assert.rejects(api.operatorVehicleRegistry(session), failure(503));
      }
      respond({ items: [{ ...one, verificationState: 'duplicate', reviewNote: 'Duplicate', canonicalVehicleId: 19 }], more: false });
      assert.equal((await api.operatorVehicleRegistry(session)).items[0].canonicalVehicleId, 19);
      respond(page([{ ...one, verificationState: 'duplicate', reviewNote: 'Duplicate' }]));
      assert.equal((await api.captainVehicleRegistry(session)).items[0].canonicalVehicleId, null);
    }
  } finally { global.fetch = originalFetch; }
});

test('registry mutations validate exact inputs before transport in both modes', async () => {
  try {
    for (const mode of ['browser', 'native']) {
      const { api, session } = setup(mode);
      const calls = respond(fixture());
      for (const body of [
        null, {}, { ...fields, captainPersonId: 9 }, { ...fields, requestId: requestId.toUpperCase().replace('1111', 'ABCD') },
        { ...fields, requestId: '00000000-0000-0000-0000-000000000000' },
        { ...fields, vehicleType: 'truck' }, { ...fields, plateNumber: ' ABC-12' },
        { ...fields, color: 'Blue\n' }, { ...fields, makeModel: 'a'.repeat(81) },
        { ...fields, color: null }, { ...fields, color: undefined },
      ]) await assert.rejects(api.registerCaptainVehicle(session, body), failure(400));
      for (const body of [{ ...update, revision: 0 }, { ...update, revision: Number.MAX_SAFE_INTEGER }, { ...update, extra: true }])
        await assert.rejects(api.updateCaptainRegisteredVehicle(session, 7, body), failure(400));
      for (const body of [{ ...select, vehicleId: 0 }, { ...select, selectionRevision: -1 }, { ...select, extra: 1 }])
        await assert.rejects(api.selectCaptainRegisteredVehicle(session, body), failure(400));
      for (const body of [
        { ...review, identityNamespace: 'Authority' }, { ...review, identityReference: 'abc-123' },
        { ...review, identityReference: null }, { ...review, canonicalVehicleId: 19 },
        { ...review, extra: true }, { ...rejected, identityNamespace: 'authority' },
        { ...rejected, note: '' }, { ...duplicate, canonicalVehicleId: 7 },
        { ...duplicate, note: '' }, { ...duplicate, identityReference: undefined },
      ]) await assert.rejects(api.reviewRegisteredVehicle(session, 7, body), failure(400));
      for (const id of [0, -1, 1.5, Number.MAX_SAFE_INTEGER + 1]) {
        await assert.rejects(api.updateCaptainRegisteredVehicle(session, id, update), failure(400));
        await assert.rejects(api.reviewRegisteredVehicle(session, id, review), failure(400));
      }
      assert.equal(calls.length, 0);
    }
  } finally { global.fetch = originalFetch; }
});

test('registry mutation receipts bind intent and reject stale or malformed replies', async () => {
  try {
    for (const mode of ['browser', 'native']) {
      const { api, session } = setup(mode);
      let calls = respond(fixture());
      assert.deepEqual(await api.registerCaptainVehicle(session, fields), fixture());
      checkTransport(calls[0], mode, 'POST', '/captain/vehicle-registry');
      assert.deepEqual(await calls[0].json(), fields);
      for (const changed of [{ plateNumber: 'OTHER' }, { color: 'Red' }, { vehicleType: 'van' }, { makeModel: 'Other' }, { revision: 2 }, { identityRevision: 2, revision: 2 }, { verificationState: 'verified' }]) {
        respond({ ...fixture(), ...changed });
        await assert.rejects(api.registerCaptainVehicle(session, fields), failure(503));
      }
      const updated = { ...fixture(), revision: 2 };
      calls = respond(updated);
      assert.deepEqual(await api.updateCaptainRegisteredVehicle(session, 7, update), updated);
      checkTransport(calls[0], mode, 'PUT', '/captain/vehicle-registry/7');
      assert.deepEqual(await calls[0].json(), update);
      for (const changed of [{ id: 8 }, { revision: 1 }, { revision: 3 }, { color: 'Red' }]) {
        respond({ ...updated, ...changed });
        await assert.rejects(api.updateCaptainRegisteredVehicle(session, 7, update), failure(503));
      }
      calls = respond({ vehicleId: 7, revision: 1 });
      assert.deepEqual(await api.selectCaptainRegisteredVehicle(session, select), { vehicleId: 7, revision: 1 });
      checkTransport(calls[0], mode, 'PUT', '/captain/vehicle-registry/selection');
      assert.deepEqual(await calls[0].json(), select);
      for (const value of [{ vehicleId: 8, revision: 1 }, { vehicleId: 7, revision: 2 }, { vehicleId: null, revision: 1 }, { vehicleId: 7, revision: 1, extra: true }]) {
        respond(value);
        await assert.rejects(api.selectCaptainRegisteredVehicle(session, select), failure(503));
      }
      for (const [body, value] of [
        [review, { ...updated, verificationState: 'verified' }],
        [duplicate, { ...updated, verificationState: 'duplicate', reviewNote: 'Already registered', canonicalVehicleId: 19 }],
        [rejected, { ...updated, verificationState: 'rejected', reviewNote: 'Evidence invalid' }],
      ]) {
        calls = respond(value);
        assert.deepEqual(await api.reviewRegisteredVehicle(session, 7, body), value);
        checkTransport(calls[0], mode, 'POST', '/operator/fleet/vehicle-registry/7/review');
        assert.deepEqual(await calls[0].json(), body);
        for (const changed of [{ id: 8 }, { revision: 1 }, { verificationState: 'pending' }, { reviewNote: 'Other' }]) {
          respond({ ...value, ...changed });
          await assert.rejects(api.reviewRegisteredVehicle(session, 7, body), failure(503));
        }
      }
      respond({ ...updated, verificationState: 'duplicate', reviewNote: 'Already registered', canonicalVehicleId: 20 });
      await assert.rejects(api.reviewRegisteredVehicle(session, 7, duplicate), failure(503));
    }
  } finally { global.fetch = originalFetch; }
});

test('authority lists and uncertain writes preserve the original request identity', async () => {
  try {
    for (const mode of ['browser', 'native']) {
      const { api, session } = setup(mode);
      const authorities = [{ namespace: 'authority', label: 'Authority' }];
      const calls = respond(authorities);
      assert.deepEqual(await api.vehicleIdentityAuthorities(session), authorities);
      checkTransport(calls[0], mode, 'GET', '/operator/fleet/vehicle-identity-authorities');
      for (const data of [null, [null], [...authorities, ...authorities],
        [{ namespace: 'Authority', label: 'Authority' }], [{ namespace: 'authority', label: ' ' }],
        [{ namespace: 'authority', label: 'Authority', private: true }]]) {
        respond(data);
        await assert.rejects(api.vehicleIdentityAuthorities(session), failure(503));
      }
      const sent = [];
      global.fetch = async req => {
        sent.push(await req.json());
        if (sent.length === 1) throw new Error('lost response');
        return Response.json(fixture());
      };
      await assert.rejects(api.registerCaptainVehicle(session, fields), failure(503));
      assert.equal(sent.length, 1);
      assert.deepEqual(await api.registerCaptainVehicle(session, fields), fixture());
      assert.deepEqual(sent, [fields, fields]);
      respond({ code: 'conflict' }, 409);
      await assert.rejects(api.registerCaptainVehicle(session, { ...fields, color: 'Red' }), failure(409));
      respond({ code: 'forbidden' }, 403);
      await assert.rejects(api.operatorVehicleRegistry(session), failure(403));
    }
  } finally { global.fetch = originalFetch; }
});
