import assert from 'node:assert/strict';
import test from 'node:test';
import { developmentCredentials, operatorDevelopmentCredentials } from './dev-session-config.ts';

const api = 'http://127.0.0.1:60282';
const identity = 'http://127.0.0.1:60281';
const email = 'customer-development@example.invalid';
const password = '0123456789abcdef0123456789abcdef';

test('native synthetic sign-in credentials require the matching local development role', () => {
  assert.deepEqual(
    developmentCredentials(true, 'android', api, identity, undefined, 'customer', 'customer', email, password),
    { identifier: email, password },
  );
  for (const [development, platform, localApi, localIdentity, role] of [
    [false, 'android', api, identity, 'customer'],
    [true, 'web', api, identity, 'customer'],
    [true, 'android', 'https://api.example.invalid', identity, 'customer'],
    [true, 'android', api, 'https://identity.example.invalid', 'customer'],
    [true, 'android', api, identity, 'captain'],
  ]) {
    assert.equal(
      developmentCredentials(development, platform, localApi, localIdentity, undefined, role, 'customer', email, password),
      null,
    );
  }
});

test('native synthetic sign-in rejects non-synthetic identities and credentials', () => {
  for (const [identifier, secret] of [
    ['customer@example.com', password],
    ['captain-development@example.invalid', password],
    [email, 'real-password'],
    [email, ''],
  ]) {
    assert.equal(
      developmentCredentials(true, 'android', api, identity, undefined, 'customer', 'customer', identifier, secret),
      null,
    );
  }
});

test('web synthetic sign-in is scoped to local development origins for the matching role', () => {
  assert.deepEqual(
    developmentCredentials(true, 'web', api, identity, 'http://customer.localhost:60279', 'customer', 'customer', email, password),
    { identifier: email, password },
  );
  assert.deepEqual(
    operatorDevelopmentCredentials(true, 'http://operator.localhost:60279', 'operator',
      'operator-development@example.invalid', password),
    { identifier: 'operator-development@example.invalid', password },
  );
  for (const origin of ['https://customer.example.com', 'http://customer.attacker.local', 'file:///tmp/index.html']) {
    assert.equal(
      developmentCredentials(true, 'web', api, identity, origin, 'customer', 'customer', email, password),
      null,
    );
    assert.equal(
      operatorDevelopmentCredentials(true, origin, 'operator', 'operator-development@example.invalid', password),
      null,
    );
  }
  assert.equal(
    developmentCredentials(false, 'web', api, identity, 'http://customer.localhost:60279', 'customer', 'customer', email, password),
    null,
  );
});
