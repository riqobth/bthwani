import test from 'node:test';
import assert from 'node:assert/strict';
import {latestPoliciesByCurrency} from './current-policies.ts';

test('each currency retains its most recent policy regardless of order', () => {
  const rows = [
    {currency: 'YER', version: 4}, {currency: 'USD', version: 2},
    {currency: 'YER', version: 1}, {currency: 'USD', version: 6},
  ];
  assert.deepEqual(latestPoliciesByCurrency(rows), [
    {currency: 'USD', version: 6}, {currency: 'YER', version: 4},
  ]);
  assert.deepEqual(latestPoliciesByCurrency([]), []);
});
