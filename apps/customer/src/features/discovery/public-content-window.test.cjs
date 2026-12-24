const assert = require('node:assert/strict');
const test = require('node:test');
const { publicContentWindow } = require('./public-content-window.ts');

test('publication ends exclusively and malformed times are hidden', () => {
  const now = Date.parse('2026-12-24T12:00:00Z');
  const items = [
    { id: 5, endsAt: null }, { id: 4 }, { id: 3, endsAt: 'invalid' },
    { id: 2, endsAt: new Date(now).toISOString() },
    { id: 1, endsAt: new Date(now + 1).toISOString() },
  ];
  const window = publicContentWindow(items, now);
  assert.ok(window.items.length === 3 && window.items[0] === items[0] && window.items[1] === items[1] && window.items[2] === items[4],
    'Only unbounded and future items remain, in source order');
  assert.equal(window.refreshAfter, 1);
  assert.equal(items.length, 5);
});

test('refresh is bounded even without an expiry and follows the earliest valid end', () => {
  const now = Date.parse('2026-12-24T12:00:00Z');
  const end = offset => new Date(now + offset).toISOString();
  assert.equal(publicContentWindow([], now).refreshAfter, 30000);
  assert.equal(publicContentWindow([{ endsAt: end(60000) }], now).refreshAfter, 30000);
  assert.equal(publicContentWindow([{ endsAt: end(8000) }, { endsAt: end(2000) }], now).refreshAfter, 2000);
  assert.equal(publicContentWindow([{ endsAt: end(-1) }], now).refreshAfter, 30000);
});
