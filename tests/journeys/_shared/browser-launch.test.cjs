const { test } = require('node:test');
const assert = require('node:assert/strict');
const { browserOptions } = require('./browser-launch.cjs');

test('Web journeys always use official Chrome with the sandbox enabled', () => {
  assert.deepEqual(browserOptions(), { headless: true, chromiumSandbox: true, channel: 'chrome' });
  assert.deepEqual(browserOptions(''), { headless: true, chromiumSandbox: true, channel: 'chrome' });
});
