import assert from "node:assert/strict";
import test from "node:test";
import {
  AccountingCommandPending, accountingCommandKey, clearAccountingCommand,
  pendingAccountingCommands, runAccountingCommand,
} from "./accounting-command.ts";

function ports() {
  const values = new Map();
  let sequence = 0;
  const storage = {
    get length() { return values.size; },
    key: i => [...values.keys()][i] ?? null,
    getItem: key => values.get(key) ?? null,
    setItem: (key, value) => values.set(key, value),
    removeItem: key => values.delete(key),
  };
  return {
    storage,
    lock: async (_key, action) => action(),
    digest: async value => (await import("node:crypto")).createHash("sha256").update(value).digest("hex"),
    id: () => `00000000-0000-4000-8000-${String(++sequence).padStart(12, "0")}`,
  };
}
const scope = "a".repeat(64);

test("an uncertain write retries the same ID and blocks changed data", async () => {
  const p = ports();
  let first;
  await assert.rejects(runAccountingCommand(scope, "allocate", { amount: 5 }, async id => {
    first = id;
    throw new Error("response lost");
  }, p));
  assert.equal(pendingAccountingCommands(scope, p.storage).length, 1);
  await assert.rejects(runAccountingCommand(scope, "allocate", { amount: 6 }, async () => {
    assert.fail("changed request must not be sent");
  }, p), AccountingCommandPending);
  const result = await runAccountingCommand(scope, "allocate", { amount: 5 }, async id => {
    assert.equal(id, first);
    return "recorded";
  }, p);
  assert.equal(result, "recorded");
  assert.equal(pendingAccountingCommands(scope, p.storage).length, 0);
});

test("checkpoints are scoped and clearing an old ID cannot remove a newer one", async () => {
  const p = ports();
  const fail = async () => { throw new Error("offline"); };
  await assert.rejects(runAccountingCommand(scope, "entry", { amount: 1 }, fail, p));
  assert.deepEqual(pendingAccountingCommands("b".repeat(64), p.storage), []);
  const [pending] = pendingAccountingCommands(scope, p.storage);
  assert.equal(pending.key, accountingCommandKey(scope, "entry"));
  await clearAccountingCommand(pending.key, "other", p.storage, p.lock);
  assert.equal(pendingAccountingCommands(scope, p.storage).length, 1);
  await clearAccountingCommand(pending.key, pending.id, p.storage, p.lock);
  assert.equal(pendingAccountingCommands(scope, p.storage).length, 0);
});
