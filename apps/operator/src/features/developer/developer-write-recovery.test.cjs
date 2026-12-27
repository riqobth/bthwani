const { test } = require("node:test");
const assert = require("node:assert/strict");
const { developerWriteNeedsReadback } = require("./developer-write-recovery.ts");

test("uncertain developer writes require reconciliation", () => {
  for (const status of [undefined, 408, 429, 500, 502, 503, 504]) {
    assert.equal(developerWriteNeedsReadback(status), true);
  }
  for (const status of [400, 401, 403, 404, 409]) {
    assert.equal(developerWriteNeedsReadback(status), false);
  }
});
