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
const { loyaltyProgramOperations } = await import('./loyalty-program.ts');
const requestId = '11111111-1111-4111-8111-111111111111';
const program = {
  id: 1, requestId, programScope: 'store', storeId: 42, revision: 1, active: true, currency: 'YER',
  pointsPerUnit: 1, eligibleMinorPerUnit: 1000, eligibleStoreIds: [42], fundingParty: 'store',
  createdAt: '2026-12-30T10:00:00Z',
};
function fixture(data, status = 200) {
  const calls = [];
  const request = async (...args) => {
    calls.push(args);
    return { data, response: { ok: status === 200, status } };
  };
  return { calls, ops: loyaltyProgramOperations({
    api: { GET: request, PUT: request }, writeHeaders: () => ({}), bounded: f => f(undefined),
  }) };
}
test('Store program reads and writes are scoped to the selected Store', async () => {
  const f = fixture(program);
  const body = { requestId, fundingParty: 'store', expectedRevision: 0, active: true, currency: 'YER',
    pointsPerUnit: 1, eligibleMinorPerUnit: 1000, eligibleStoreIds: [42] };
  assert.deepEqual(await f.ops.readStoreLoyaltyProgram({}, 42), program);
  assert.deepEqual(await f.ops.writeStoreLoyaltyProgram({}, 42, body), program);
  assert.equal(f.calls[0][0], '/stores/{id}/loyalty-program');
  assert.equal(f.calls[1][1].params.path.id, 42);
  await assert.rejects(f.ops.readStoreLoyaltyProgram({}, 43), { status: 503 });
  await assert.rejects(f.ops.writeStoreLoyaltyProgram({}, 42, { ...body, fundingParty: 'platform' }), { status: 400 });
  await assert.rejects(f.ops.writeStoreLoyaltyProgram({}, 42, { ...body, eligibleStoreIds: [43] }), { status: 400 });
});
test('Platform responses reject Store scope and duplicate eligibility', async () => {
  const platform = { ...program, programScope: 'platform', storeId: null, fundingParty: 'platform' };
  assert.deepEqual(await fixture(platform).ops.readPlatformLoyaltyProgram({}), platform);
  await assert.rejects(fixture(program).ops.readPlatformLoyaltyProgram({}), { status: 503 });
  await assert.rejects(fixture({ ...platform, eligibleStoreIds: [42, 42] }).ops.readPlatformLoyaltyProgram({}), { status: 503 });
  await assert.rejects(fixture(null, 409).ops.readPlatformLoyaltyProgram({}), { status: 409 });
});
