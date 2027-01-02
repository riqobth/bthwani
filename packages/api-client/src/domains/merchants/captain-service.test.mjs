import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier, context, next) {
  try { return next(specifier, context); }
  catch (error) {
    if (specifier.startsWith('.') && !/\.[a-z]+$/i.test(specifier))
      return next(`${specifier}.ts`, context);
    throw error;
  }
}});
const {storesOperations} = await import('./stores.ts');
const {createClientContext} = await import('../../client-context.ts');
const session = {mode: 'native', token: 'captain-session'};
const availability = {
  revision: '7', remainingSeconds: 60, service: 'delivery', requestedService: 'none',
};
function fixture(data, status = 200) {
  const calls = [];
  const context = createClientContext('https://api.example', 'https://identity.example', 'native');
  const call = method => async (path, options) => {
    calls.push({method, path, options});
    return {data, response: {ok: status === 200, status}};
  };
  return {calls, operations: storesOperations({...context, api: {GET: call('GET'), PUT: call('PUT')}})};
}
test('availability reads current and requested service from the contract', async () => {
  const {operations, calls} = fixture(availability);
  assert.deepEqual(await operations.availability(session), availability);
  assert.equal(calls[0].path, '/captain/availability');
  assert.deepEqual(calls[0].options.headers, {'X-Session-Token': session.token});
  for (const value of [
    {...availability, service: 'unknown'},
    {...availability, requestedService: 'unassigned'},
    {...availability, revision: '0'},
    {...availability, remainingSeconds: -1},
    {...availability, extra: true},
    {revision: '7', remainingSeconds: 60},
  ]) await assert.rejects(fixture(value).operations.availability(session), {status: 503});
});
test('service change sends the requested service and verifies the response', async () => {
  const {operations, calls} = fixture({service: 'passenger'});
  assert.deepEqual(await operations.requestCaptainService(session, 'passenger'), {service: 'passenger'});
  assert.equal(calls[0].method, 'PUT');
  assert.equal(calls[0].path, '/captain/service-request');
  assert.deepEqual(calls[0].options.body, {service: 'passenger'});
  assert.deepEqual(calls[0].options.headers, {'X-Session-Token': session.token});
  await assert.rejects(operations.requestCaptainService(session, 'unknown'), {status: 400});
  assert.equal(calls.length, 1);
  for (const data of [undefined, {service: 'delivery'}, {service: 'passenger', extra: true}])
    await assert.rejects(fixture(data).operations.requestCaptainService(session, 'passenger'), {status: 503});
  for (const status of [401, 403, 409, 503])
    await assert.rejects(fixture(undefined, status).operations.requestCaptainService(session, 'passenger'), {status});
});
