const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { newestMtime } = require('./fixture-role-bundle.cjs');

test('Web freshness ignores test-only changes and detects production changes', () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bthwani-web-freshness-'));
  try {
    const write = (name, time) => {
      const file = path.join(root, name);
      fs.writeFileSync(file, '');
      fs.utimesSync(file, time, time);
    };
    write('screen.tsx', 100);
    write('screen.test.cjs', 200);
    write('screen.checks.cjs', 300);
    assert.equal(newestMtime(root), 100000);
    write('screen.tsx', 400);
    assert.equal(newestMtime(root), 400000);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});
