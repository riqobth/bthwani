const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { observeAlerts } = require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'packages/ui-expo/src/features/foreground-alerts/alert-state.js'));

test('initial inbox is silent and later events are delivered once', () => {
  const initial = observeAlerts(undefined, ['1', '2']);
  assert.deepEqual(initial.fresh, []);
  const next = observeAlerts(initial.seen, ['2', '3', '3']);
  assert.deepEqual(next.fresh, ['3']);
  assert.deepEqual(observeAlerts(next.seen, ['1', '3']).fresh, []);
  assert.deepEqual(observeAlerts(next.seen, []).fresh, []);
  assert.deepEqual([...initial.seen], ['1', '2']);
});

test('alert history stays bounded', () => {
  const keys = Array.from({ length: 2100 }, (_, i) => String(i));
  const result = observeAlerts(new Set(), keys);
  assert.equal(result.seen.size, 2048);
  assert.equal(result.seen.has('0'), false);
  assert.equal(result.seen.has('2099'), true);
});
