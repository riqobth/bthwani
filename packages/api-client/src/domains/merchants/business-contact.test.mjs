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

const { businessContactOperations, validSaveStoreBusinessContact } = await import('./business-contact.ts');
const { createClientContext } = await import('../../client-context.ts');
const session = { mode: 'native', token: 'test-token' };
const command = {
  requestId: '00000000-0000-4000-8000-000000000001',
  revision: '2', contactOnly: true, phone: '+967123456789', whatsapp: null,
};
const saved = { storeId: 10, revision: '3', contactOnly: true, phone: command.phone, whatsapp: null };
const published = { contactOnly: true, phone: command.phone, whatsapp: null };

function fixture(data, status = 200) {
  const calls = [];
  const context = createClientContext('https://api.example', 'https://identity.example', 'native');
  const call = method => async (path, options) => {
    calls.push({ method, path, options });
    return { data, response: { ok: status === 200, status } };
  };
  return {
    calls,
    operations: businessContactOperations({ ...context, api: { GET: call('GET'), PUT: call('PUT') } }),
  };
}

test('owner reads and writes are authenticated; the public projection has no session', async () => {
  const owner = fixture(saved);
  assert.deepEqual(await owner.operations.storeBusinessContact(session, 10), saved);
  assert.deepEqual(await owner.operations.setStoreBusinessContact(session, 10, command), saved);
  for (const [index, method] of ['GET', 'PUT'].entries()) {
    const call = owner.calls[index];
    assert.equal(call.method, method);
    assert.equal(call.path, '/stores/{id}/business-contact');
    assert.ok(call.options.signal instanceof AbortSignal);
    assert.deepEqual(call.options.headers, { 'X-Session-Token': session.token });
    assert.deepEqual(call.options.params, { path: { id: 10 } });
    assert.deepEqual(call.options.body, index === 1 ? command : undefined);
  }
  const publicRead = fixture(published);
  assert.deepEqual(await publicRead.operations.publicStoreBusinessContact(10), published);
  const call = publicRead.calls[0];
  assert.equal(call.method, 'GET');
  assert.equal(call.path, '/stores/{id}/business-contact/public');
  assert.ok(call.options.signal instanceof AbortSignal);
  assert.deepEqual(call.options.params, { path: { id: 10 } });
  assert.equal(call.options.headers, undefined);
});

test('contact commands require canonical complete values before sending', async () => {
  assert.equal(validSaveStoreBusinessContact(command), true);
  assert.equal(validSaveStoreBusinessContact({ ...command, contactOnly: false, phone: null, whatsapp: '+12345678' }), true);
  const { operations, calls } = fixture(saved);
  for (const input of [
    null, {}, { ...command, extra: true }, { ...command, requestId: 'invalid' },
    { ...command, requestId: '00000000-0000-0000-0000-000000000000' },
    { ...command, revision: '02' }, { ...command, revision: '-1' },
    { ...command, revision: String(Number.MAX_SAFE_INTEGER) }, { ...command, contactOnly: 1 },
    { ...command, phone: '967123456789' }, { ...command, phone: '+012345678' },
    { ...command, phone: '+1234567890123456' }, { ...command, whatsapp: undefined },
  ]) {
    assert.equal(validSaveStoreBusinessContact(input), false);
    await assert.rejects(operations.setStoreBusinessContact(session, 10, input), { status: 400 });
  }
  for (const id of [0, -1, 1.5, Number.MAX_SAFE_INTEGER + 1]) {
    await assert.rejects(operations.storeBusinessContact(session, id), { status: 400 });
    await assert.rejects(operations.setStoreBusinessContact(session, id, command), { status: 400 });
    await assert.rejects(operations.publicStoreBusinessContact(id), { status: 400 });
  }
  assert.equal(calls.length, 0);
});

test('owner and public responses reject malformed or private fields', async () => {
  for (const data of [
    null, [], {}, { ...saved, storeId: 11 }, { ...saved, revision: '01' },
    { ...saved, revision: 3 }, { ...saved, contactOnly: null }, { ...saved, phone: '+0' },
    { ...saved, whatsapp: undefined }, { ...saved, privateEmail: 'private@example.invalid' },
  ]) {
    await assert.rejects(fixture(data).operations.storeBusinessContact(session, 10), { status: 503 });
  }
  for (const data of [
    null, [], {}, { ...published, storeId: 10 }, { ...published, contactOnly: 'true' },
    { ...published, phone: '123456789' }, { ...published, whatsapp: undefined },
  ]) {
    await assert.rejects(fixture(data).operations.publicStoreBusinessContact(10), { status: 503 });
  }
  for (const data of [
    null, { ...saved, revision: '2' }, { ...saved, revision: '4' },
    { ...saved, contactOnly: false }, { ...saved, phone: null }, { ...saved, whatsapp: '+12345678' },
  ]) {
    await assert.rejects(fixture(data).operations.setStoreBusinessContact(session, 10, command), { status: 503 });
  }
});

test('HTTP errors preserve status and never retry', async () => {
  for (const status of [401, 403, 404, 409, 503]) {
    const { operations, calls } = fixture(null, status);
    await assert.rejects(operations.storeBusinessContact(session, 10), { status });
    await assert.rejects(operations.setStoreBusinessContact(session, 10, command), { status });
    await assert.rejects(operations.publicStoreBusinessContact(10), { status });
    assert.equal(calls.length, 3);
  }
});
