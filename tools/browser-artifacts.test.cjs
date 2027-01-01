const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const { screenshotPath } = require('./browser-artifacts.cjs');

test('screenshots use a private directory and accept only filenames', () => {
  const first = screenshotPath('first.png');
  const directory = path.dirname(first);
  try {
    assert.equal(path.dirname(screenshotPath('second.png')), directory);
    if (process.platform !== 'win32') assert.equal(fs.statSync(directory).mode & 0o077, 0);
    for (const name of ['../outside.png', '/tmp/outside.png', 'nested/file.png', 'file.txt']) {
      assert.throws(() => screenshotPath(name));
    }
  } finally {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});
