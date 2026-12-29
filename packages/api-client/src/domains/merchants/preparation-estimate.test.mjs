import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';
import test from 'node:test';

registerHooks({
  resolve(specifier, context, next) {
    try { return next(specifier, context); }
    catch (error) {
      if (specifier.startsWith('.') && !/\.[a-z]+$/i.test(specifier)) {
        return next(`${specifier}.ts`, context);
      }
      throw error;
    }
  },
});

const { preparationEstimateOperations, validSaveStorePreparationEstimate } = await import('./preparation-estimate.ts');
const { createClientContext } = await import('../../client-context.ts');
const session = { mode: 'native', token: 'test-token' };
const command = { requestId: '00000000-0000-4000-8000-000000000001', revision: '2', minutes: 25 };
const saved = { storeId: 10, revision: '3', minutes: 25 };
const order = { orderId: 30, revision: '2', minutes: 15 };

function fixture(data, status = 200) {
  const calls = [];
  const context = createClientContext('https://api.example', 'https://identity.example', 'native');
  const call = method => async (path, options) => {
    calls.push({ method, path, options });
    return { data, response: { ok: status >= 200 && status < 300, status } };
  };
  return {
    calls,
    operations: preparationEstimateOperations({ ...context, api: { GET: call('GET'), PUT: call('PUT') } }),
  };
}

test('owner and order reads use session headers; public reads omit them', async () => {
  const store = fixture(saved);
  assert.deepEqual(await store.operations.storePreparationEstimate(session, 10), saved);
  assert.deepEqual(await store.operations.publicStorePreparationEstimate(10), saved);
  const write = fixture(saved);
  assert.deepEqual(await write.operations.setStorePreparationEstimate(session, 10, command), saved);
  const orderRead = fixture(order);
  assert.deepEqual(await orderRead.operations.orderStorePreparationEstimate(session, 30), order);
  for (const [call, method, path, id, authenticated] of [
    [store.calls[0], 'GET', '/stores/{id}/preparation-estimate', 10, true],
    [store.calls[1], 'GET', '/stores/{id}/preparation-estimate/public', 10, false],
    [write.calls[0], 'PUT', '/stores/{id}/preparation-estimate', 10, true],
    [orderRead.calls[0], 'GET', '/orders/{id}/preparation/estimate', 30, true],
  ]) {
    assert.equal(call.method, method);
    assert.equal(call.path, path);
    assert.ok(call.options.signal instanceof AbortSignal);
    assert.deepEqual(call.options.params, { path: { id } });
    assert.deepEqual(call.options.headers, authenticated ? { 'X-Session-Token': session.token } : undefined);
  }
  assert.deepEqual(write.calls[0].options.body, command);
});

test('order 204 and unconfigured or cleared estimates remain distinct', async () => {
  assert.equal(await fixture(undefined, 204).operations.orderStorePreparationEstimate(session, 30), null);
  const empty = { storeId: 10, revision: '0', minutes: null };
  assert.deepEqual(await fixture(empty).operations.publicStorePreparationEstimate(10), empty);
  assert.deepEqual(await fixture(empty).operations.storePreparationEstimate(session, 10), empty);
  const cleared = { ...saved, minutes: null };
  assert.deepEqual(await fixture(cleared).operations.setStorePreparationEstimate(session, 10, { ...command, minutes: null }), cleared);
});

test('valid commands and IDs are checked before requests', async () => {
  const { operations, calls } = fixture(saved);
  for (const minutes of [null, 1, 2147483647]) {
    assert.equal(validSaveStorePreparationEstimate({ ...command, minutes }), true);
  }
  for (const input of [
    null, {}, { ...command, extra: true }, { ...command, requestId: 'bad' },
    { ...command, requestId: '00000000-0000-0000-0000-000000000000' },
    { ...command, revision: '02' }, { ...command, revision: '-1' },
    { ...command, revision: String(Number.MAX_SAFE_INTEGER) },
    ...[undefined, 0, -1, 1.5, 2147483648, '25'].map(minutes => ({ ...command, minutes })),
  ]) {
    assert.equal(validSaveStorePreparationEstimate(input), false);
    await assert.rejects(operations.setStorePreparationEstimate(session, 10, input), { status: 400 });
  }
  for (const id of [0, -1, 1.5, Number.MAX_SAFE_INTEGER + 1]) {
    await assert.rejects(operations.storePreparationEstimate(session, id), { status: 400 });
    await assert.rejects(operations.publicStorePreparationEstimate(id), { status: 400 });
    await assert.rejects(operations.orderStorePreparationEstimate(session, id), { status: 400 });
    await assert.rejects(operations.setStorePreparationEstimate(session, id, command), { status: 400 });
  }
  assert.equal(calls.length, 0);
});

test('write accepts only the exact original receipt on replay', async () => {
  const replay = fixture(saved);
  assert.deepEqual(await replay.operations.setStorePreparationEstimate(session, 10, command), saved);
  assert.deepEqual(await replay.operations.setStorePreparationEstimate(session, 10, command), saved);
  assert.deepEqual(replay.calls.map(call => call.options.body), [command, command]);
  for (const data of [
    null, {}, { ...saved, storeId: 11 }, { ...saved, revision: '2' }, { ...saved, revision: '4' },
    { ...saved, minutes: 26 }, { ...saved, extra: true },
  ]) {
    await assert.rejects(fixture(data).operations.setStorePreparationEstimate(session, 10, command), { status: 503 });
  }
});

test('reads reject malformed scope and values', async () => {
  for (const data of [
    null, [], {}, { ...saved, storeId: 11 }, { ...saved, revision: '03' },
    { ...saved, revision: '0' }, { ...saved, minutes: 0 }, { ...saved, minutes: 2147483648 },
    { ...saved, minutes: '25' }, { ...saved, extra: true },
  ]) {
    await assert.rejects(fixture(data).operations.storePreparationEstimate(session, 10), { status: 503 });
    await assert.rejects(fixture(data).operations.publicStorePreparationEstimate(10), { status: 503 });
  }
  for (const data of [saved, { ...order, orderId: 31 }, { ...order, revision: '0' }, { ...order, minutes: -1 }]) {
    await assert.rejects(fixture(data).operations.orderStorePreparationEstimate(session, 30), { status: 503 });
  }
});

test('HTTP errors retain their status and are not retried', async () => {
  for (const status of [401, 403, 404, 409, 503]) {
    const { operations, calls } = fixture(null, status);
    await assert.rejects(operations.storePreparationEstimate(session, 10), { status });
    await assert.rejects(operations.publicStorePreparationEstimate(10), { status });
    await assert.rejects(operations.orderStorePreparationEstimate(session, 30), { status });
    await assert.rejects(operations.setStorePreparationEstimate(session, 10, command), { status });
    assert.equal(calls.length, 4);
  }
});
