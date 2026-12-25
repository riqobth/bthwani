const {test, beforeEach} = require("node:test");
const assert = require("node:assert/strict");
const {
  validExecutionCommand, executionAction, executionPrefix, savedExecutionCommands,
  saveExecutionCommand, removeExecutionCommand,
} = require("./service-execution-checkpoint.ts");
const {createServiceRequestNavigation} = require("./service-request-navigation.ts");

class Storage {
  constructor() { this.values = new Map(); }
  get length() { return this.values.size; }
  key(i) { return [...this.values.keys()][i] ?? null; }
  getItem(k) { return this.values.get(k) ?? null; }
  setItem(k, v) { this.values.set(k, String(v)); }
  removeItem(k) { this.values.delete(k); }
}
beforeEach(() => { globalThis.localStorage = new Storage(); });
const account = "a".repeat(64), other = "b".repeat(64);
const command = {id: 45, commandId: "3e21a0f5-428d-44be-947c-6d8876dce781", revision: 7, action: "start"};

test("only accepted and in-progress requests offer their next execution action", () => {
  assert.equal(executionAction("accepted"), "start");
  assert.equal(executionAction("in_progress"), "complete");
  for (const status of ["requested", "quoted", "cancelled", "completed", "unknown"])
    assert.equal(executionAction(status), null);
});

test("execution checkpoints accept only bounded identifiers and explicit actions", () => {
  assert.equal(validExecutionCommand(command), true);
  for (const changed of [
    {...command, id: 0}, {...command, revision: 0}, {...command, revision: 1.5},
    {...command, revision: Number.MAX_SAFE_INTEGER}, {...command, action: "cancel"},
    {...command, commandId: "00000000-0000-0000-0000-000000000000"},
    {...command, extra: "private"},
  ]) assert.equal(validExecutionCommand(changed), false);
  assert.throws(() => executionPrefix("not-an-account"));
});

test("a lost response retains the exact command within its account until removed", () => {
  saveExecutionCommand(account, command);
  saveExecutionCommand(account, {action: command.action, revision: command.revision,
    commandId: command.commandId, id: command.id});
  assert.deepEqual(savedExecutionCommands(account), [command]);
  assert.deepEqual(savedExecutionCommands(other), []);
  assert.throws(() => saveExecutionCommand(account, {...command, revision: 8}));
  assert.throws(() => saveExecutionCommand(account, {
    ...command, commandId: "a8e5f7cd-431f-4df0-8e46-e598dd2d1fb8", action: "complete",
  }));
  saveExecutionCommand(other, {...command, action: "complete"});
  removeExecutionCommand(account, command);
  assert.deepEqual(savedExecutionCommands(account), []);
  assert.equal(savedExecutionCommands(other).length, 1);
});

test("invalid persisted commands fail closed and cannot be overwritten", () => {
  localStorage.setItem(executionPrefix(account) + command.commandId, '{"private":"text"}');
  assert.throws(() => savedExecutionCommands(account));
  assert.throws(() => saveExecutionCommand(account, command));
  localStorage.setItem(executionPrefix(account) + command.commandId, JSON.stringify({...command, revision: 0}));
  assert.throws(() => savedExecutionCommands(account));
  localStorage.setItem(executionPrefix(account) + command.commandId, JSON.stringify({
    ...command, commandId: "a8e5f7cd-431f-4df0-8e46-e598dd2d1fb8",
  }));
  assert.throws(() => savedExecutionCommands(account));
});

test("checkpoint storage failures and changed keys do not permit a write", () => {
  assert.throws(() => removeExecutionCommand(account, {...command, revision: 0}));
  assert.throws(() => saveExecutionCommand(account, {...command, action: "cancel"}));
  // A concurrent tab may write between the inventory and the key read.
  localStorage.getItem = () => "unexpected";
  assert.throws(() => saveExecutionCommand(account, command));
  globalThis.localStorage = new Storage();
  localStorage.setItem = () => {};
  assert.throws(() => saveExecutionCommand(account, command));
});

test("two concurrently saved commands can each be replayed without admitting a new command", () => {
  const otherCommand = {...command, commandId: "a8e5f7cd-431f-4df0-8e46-e598dd2d1fb8", id: 46};
  // Simulate two tabs that both observed empty storage before either wrote.
  localStorage.setItem(executionPrefix(account) + command.commandId, JSON.stringify(command));
  localStorage.setItem(executionPrefix(account) + otherCommand.commandId, JSON.stringify(otherCommand));
  saveExecutionCommand(account, command);
  saveExecutionCommand(account, otherCommand);
  assert.throws(() => saveExecutionCommand(account, {...otherCommand, action: "complete"}));
  assert.throws(() => saveExecutionCommand(account, {...command,
    commandId: "b8e5f7cd-431f-4df0-8e46-e598dd2d1fb8"}));
  removeExecutionCommand(account, command);
  assert.deepEqual(savedExecutionCommands(account), [otherCommand]);
  saveExecutionCommand(account, otherCommand);
});

test("a late execution response cannot replace a later selection or its quote dialog", async () => {
  const navigation = createServiceRequestNavigation();
  const visit = navigation.capture();
  let resolve;
  const response = new Promise(r => { resolve = r; });
  let selected = 45, dialog = null;
  const completed = response.then(() => navigation.applyIfCurrent(visit, () => {
    selected = 45;
    dialog = null;
  }));
  navigation.advance();
  selected = 46;
  navigation.advance();
  dialog = "quote for 46";
  resolve();
  assert.equal(await completed, false);
  assert.equal(selected, 46);
  assert.equal(dialog, "quote for 46");
  assert.equal(navigation.applyIfCurrent(navigation.capture(), () => { dialog = null; }), true);
  assert.equal(dialog, null);
});
