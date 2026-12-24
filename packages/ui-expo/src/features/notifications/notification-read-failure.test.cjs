const assert = require('node:assert/strict');
const test = require('node:test');
const { notificationReadFailure } = require('./notification-read-failure.ts');

test('scope denial requires reauthorization and a missing resource requires explicit reload', () => {
  for (const status of [401, 403]) assert.ok(notificationReadFailure(status) === 'scope-denied', 'scope denial');
  assert.ok(notificationReadFailure(404) === 'missing', 'missing resource');
});

test('other HTTP and network failures remain retryable', () => {
  for (const status of [undefined, 0, 200, 400, 409, 429, 500, 503])
    assert.ok(notificationReadFailure(status) === 'retry', 'retryable failure');
});
