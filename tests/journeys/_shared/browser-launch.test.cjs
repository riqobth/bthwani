const { test } = require('node:test');
const assert = require('node:assert/strict');
const { browserOptions } = require('./browser-launch.cjs');

test('bundled Chromium and official Chrome both require the sandbox', () => {
  assert.deepEqual(browserOptions(''), { headless: true, chromiumSandbox: true });
  assert.deepEqual(browserOptions('chrome'), { headless: true, chromiumSandbox: true, channel: 'chrome' });
});

test('unsupported channels fail before browser launch', () => {
  assert.throws(() => browserOptions('invalid'), /BTHWANI_BROWSER_CHANNEL/);
});
