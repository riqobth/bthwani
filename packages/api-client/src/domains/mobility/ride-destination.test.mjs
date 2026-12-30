import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier, context, next) {
  try { return next(specifier, context); } catch (error) {
    if (specifier.startsWith('.') && !/\.[a-z]+$/i.test(specifier)) return next(specifier + '.ts', context);
    throw error;
  }
}});
const { parseRideDestinationChange, rideDestinationOperations } = await import('./ride-destination.ts');
const id = '00000000-0000-4000-8000-000000000001';
const destination = { areaId: 3, address: 'New', latitude: 15, longitude: 44 };
const change = {
  id, rideId: 1, baseRevision: 4, state: 'proposed',
  original: { areaId: 2, address: 'Original', fareMinor: 90000, currency: 'YER' },
  destination, proposalMinor: 100000, ceilingMinor: 160000,
  basis: { currency: 'YER', isEstimate: true, basisSummary: 'Planned route', minimumFareMinor: 80000, estimatedTotalMinor: 80000 },
  expiresAt: '2099-01-01T00:00:00Z', appliedRevision: null, supportCaseId: null,
};

test('destination changes preserve the exact ride, fare basis and decision', () => {
  assert.deepEqual(parseRideDestinationChange(change, 1, id), change);
  for (const bad of [
    { ...change, rideId: 2 }, { ...change, id: 'invalid' },
    { ...change, destination: { ...destination, longitude: null } },
    { ...change, proposalMinor: 160001 }, { ...change, basis: { ...change.basis, currency: 'USD' } },
    { ...change, state: 'accepted' }, { ...change, state: 'support' },
    { ...change, state: 'requested', appliedRevision: 5 },
  ]) assert.throws(() => parseRideDestinationChange(bad, 1, id), { status: 503 });
});

test('destination commands and exact recovery use scoped endpoints', async () => {
  const calls = [];
  const ops = rideDestinationOperations({
    bounded: fn => fn('signal'), headers: () => ({}), writeHeaders: () => ({}),
    api: {
      GET: async (path, options) => { calls.push({path, options}); return { response: { ok: true }, data: change }; },
      POST: async (path, options) => { calls.push({path, options}); return { response: { ok: true }, data: change }; },
    },
  });
  assert.deepEqual(await ops.rideDestinationChange({}, 1, id), change);
  assert.equal(calls[0].path, '/mobility/ride-destinations/{id}/{changeId}');
  assert.equal(calls[0].options.cache, 'no-store');
  await ops.changeRideDestination({}, 1, { id, revision: 4, action: 'propose', amountMinor: 100000 });
  assert.equal(calls[1].path, '/mobility/ride-destinations/{id}');
  for (const command of [
    { id, revision: 4, action: 'request', destination: { ...destination, latitude: null } },
    { id, revision: 4, action: 'accept', amountMinor: 1 },
    { id, revision: 4, action: 'propose', amountMinor: 0 },
  ]) await assert.rejects(ops.changeRideDestination({}, 1, command), { status: 400 });
  assert.equal(calls.length, 2);
});
