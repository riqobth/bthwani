import test from 'node:test';
import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';

registerHooks({
  resolve(specifier, context, nextResolve) {
    if ((specifier.startsWith('./') || specifier.startsWith('../')) && !/\.(ts|mjs|js)$/.test(specifier)) {
      return nextResolve(specifier + '.ts', context);
    }
    return nextResolve(specifier, context);
  },
});

const { supportTempAccessOperations } = await import('./support-temp-access.ts');

const reqId = '11111111-1111-4111-8111-111111111111';
const revokeReqId = '22222222-2222-4222-8222-222222222222';
const activeGrant = {
  id: 10,
  requestId: reqId,
  supportPersonId: 5,
  targetPersonId: 7101,
  grantedByPersonId: 5,
  scopeKind: 'account',
  scopeId: 7101,
  readOnly: true,
  reason: 'مراجعة تذكرة دعم العميل',
  expiresAt: '2026-12-30T12:00:00Z',
  revokedAt: null,
  revision: 1,
  state: 'active',
  createdAt: '2026-12-30T11:00:00Z',
};

function fixture(data, status = 200) {
  const calls = [];
  const request = async (...args) => {
    calls.push(args);
    return { data, response: { ok: status >= 200 && status < 300, status } };
  };
  return {
    calls,
    ops: supportTempAccessOperations({
      api: { GET: request, POST: request },
      writeHeaders: () => ({}),
      bounded: (f) => f(undefined),
    }),
  };
}

test('lists temporary support access grants and validates shape', async () => {
  const f = fixture([activeGrant]);
  assert.deepEqual(await f.ops.listSupportTempAccess({}), [activeGrant]);
  assert.equal(f.calls[0][0], '/identity/support-access');

  await assert.rejects(fixture({ not: 'array' }).ops.listSupportTempAccess({}), { status: 503 });
  await assert.rejects(fixture([{ ...activeGrant, readOnly: false }]).ops.listSupportTempAccess({}), { status: 503 });
  await assert.rejects(fixture([{ ...activeGrant, scopeKind: 'global' }]).ops.listSupportTempAccess({}), { status: 503 });
  await assert.rejects(fixture([{ ...activeGrant, state: 'revoked', revokedAt: null }]).ops.listSupportTempAccess({}), { status: 503 });
  await assert.rejects(fixture([{ ...activeGrant, state: 'active', revokedAt: '2026-12-30T11:30:00Z' }]).ops.listSupportTempAccess({}), { status: 503 });
  await assert.rejects(fixture([{ ...activeGrant, expiresAt: '2026-12-30T10:59:00Z' }]).ops.listSupportTempAccess({}), { status: 503 });
});

test('validates grant inputs and response matching', async () => {
  const input = {
    requestId: reqId,
    supportPersonId: 5,
    targetPersonId: 7101,
    scopeKind: 'account',
    scopeId: 7101,
    ttlSeconds: 3600,
    reason: 'مراجعة تذكرة دعم العميل',
  };
  const f = fixture(activeGrant, 201);
  assert.deepEqual(await f.ops.grantSupportTempAccess({}, input), activeGrant);
  assert.equal(f.calls[0][0], '/identity/support-access');

  for (const patch of [
    { requestId: '00000000-0000-0000-0000-000000000000' },
    { requestId: '11111111-1111-4111-8111-AAAAAAAAAAAA' },
    { supportPersonId: 0 },
    { targetPersonId: -1 },
    { scopeKind: 'invalid' },
    { scopeId: 0 },
    { ttlSeconds: 59 },
    { ttlSeconds: 14401 },
    { ttlSeconds: 120.5 },
    { reason: '' },
    { reason: ' سبب غير مشذب ' },
    { reason: 'أ'.repeat(241) },
  ]) {
    await assert.rejects(fixture(activeGrant, 201).ops.grantSupportTempAccess({}, { ...input, ...patch }), { status: 400 });
  }

  await assert.rejects(
    fixture({ ...activeGrant, scopeId: 9999 }, 201).ops.grantSupportTempAccess({}, input),
    { status: 503 },
  );
  await assert.rejects(
    fixture({ ...activeGrant, readOnly: false }, 201).ops.grantSupportTempAccess({}, input),
    { status: 503 },
  );
});

test('verifies active scope grant and rejects mismatched or inactive results', async () => {
  const f = fixture(activeGrant);
  assert.deepEqual(await f.ops.verifySupportTempAccess({}, 'account', 7101), activeGrant);
  assert.equal(f.calls[0][0], '/identity/support-access/verify');
  assert.deepEqual(f.calls[0][1].params, { query: { scopeKind: 'account', scopeId: 7101 } });

  await assert.rejects(fixture(activeGrant).ops.verifySupportTempAccess({}, 'invalid', 7101), { status: 400 });
  await assert.rejects(fixture(activeGrant).ops.verifySupportTempAccess({}, 'order', 0), { status: 400 });
  await assert.rejects(fixture(activeGrant).ops.verifySupportTempAccess({}, 'order', 7101), { status: 503 });
  await assert.rejects(
    fixture({ ...activeGrant, state: 'expired' }).ops.verifySupportTempAccess({}, 'account', 7101),
    { status: 503 },
  );
  await assert.rejects(fixture({}, 403).ops.verifySupportTempAccess({}, 'account', 7101), { status: 403 });
});

test('revokes grant with expectedRevision and validates response', async () => {
  const input = {
    requestId: revokeReqId,
    expectedRevision: 1,
    reason: 'انتهت الحاجة للمراجعة',
  };
  const revoked = {
    ...activeGrant,
    state: 'revoked',
    revokedAt: '2026-12-30T11:30:00Z',
    revision: 2,
  };
  const f = fixture(revoked);
  assert.deepEqual(await f.ops.revokeSupportTempAccess({}, 10, input), revoked);
  assert.equal(f.calls[0][0], '/identity/support-access/{id}/revoke');

  await assert.rejects(fixture(revoked).ops.revokeSupportTempAccess({}, 0, input), { status: 400 });
  await assert.rejects(fixture(revoked).ops.revokeSupportTempAccess({}, 10, { ...input, expectedRevision: 0 }), { status: 400 });
  await assert.rejects(fixture(revoked).ops.revokeSupportTempAccess({}, 10, { ...input, reason: '  ' }), { status: 400 });
  await assert.rejects(fixture(activeGrant).ops.revokeSupportTempAccess({}, 10, input), { status: 503 });
  await assert.rejects(fixture({}, 409).ops.revokeSupportTempAccess({}, 10, input), { status: 409 });
});
