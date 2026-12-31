import assert from 'node:assert/strict';
import test from 'node:test';
import { nativeDevelopmentCredentials } from './dev-session-config.ts';

const api = 'http://127.0.0.1:60282';
const identity = 'http://127.0.0.1:60281';
const email = 'customer-development@example.invalid';
const password = '0123456789abcdef0123456789abcdef';

test('native synthetic sign-in credentials require the matching local development role', () => {
  assert.deepEqual(
    nativeDevelopmentCredentials(true, 'android', api, identity, 'customer', 'customer', email, password),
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
      nativeDevelopmentCredentials(development, platform, localApi, localIdentity, role, 'customer', email, password),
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
      nativeDevelopmentCredentials(true, 'android', api, identity, 'customer', 'customer', identifier, secret),
      null,
    );
  }
});
