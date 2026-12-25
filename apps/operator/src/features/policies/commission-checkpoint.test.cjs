const {test, beforeEach} = require('node:test');
const assert = require('node:assert/strict');
const {readCommissionCheckpoints, saveCommissionCheckpoint, removeCommissionCheckpoint,
  archiveCommissionCheckpoint, readArchivedCommissionCheckpoints, restoreCommissionCheckpoint} = require('./commission-checkpoint.ts');

class Storage {
  values = new Map();
  get length() { return this.values.size; }
  key(i) { return [...this.values.keys()][i] ?? null; }
  getItem(k) { return this.values.get(k) ?? null; }
  setItem(k, v) { this.values.set(k, String(v)); }
  removeItem(k) { this.values.delete(k); }
}
beforeEach(() => { globalThis.localStorage = new Storage(); });
const scope = 'a'.repeat(64), other = 'b'.repeat(64);
const command = {storeId:7, commissionBps:500, revision:2, requestId:'82010000-0000-4000-8000-000000000001'};

test('a pending commission publication survives navigation and remains account scoped', () => {
  assert.deepEqual(readCommissionCheckpoints(scope), []);
  saveCommissionCheckpoint(scope, command);
  assert.deepEqual(readCommissionCheckpoints(scope), [command]);
  assert.deepEqual(readCommissionCheckpoints(other), []);
  assert.throws(() => saveCommissionCheckpoint(scope, {...command, commissionBps:600}));
  assert.throws(() => saveCommissionCheckpoint(scope, {...command, requestId:'82010000-0000-4000-8000-000000000002'}));
  removeCommissionCheckpoint(scope, command);
  assert.deepEqual(readCommissionCheckpoints(scope), []);
});

test('invalid or misplaced saved commands block new writes', () => {
  for (const bad of [{...command, revision:-1}, {...command, storeId:0}, {...command, requestId:'bad'},
    {...command, commissionBps:5001}, {...command, extra:1}]) {
    assert.throws(() => saveCommissionCheckpoint(scope, bad));
  }
  localStorage.setItem('bthwani.commission-policy.v1.'+scope+'.'+command.requestId, JSON.stringify({...command, private:true}));
  assert.throws(() => readCommissionCheckpoints(scope));
  assert.throws(() => saveCommissionCheckpoint(scope, command));
  assert.throws(() => readCommissionCheckpoints('unverified'));
});

test('unresolved publications isolate stores and preserve archived intent', () => {
  const otherStore = {...command, storeId:8, requestId:'82010000-0000-4000-8000-000000000002'};
  saveCommissionCheckpoint(scope, command);
  saveCommissionCheckpoint(scope, otherStore);
  assert.deepEqual(readCommissionCheckpoints(scope), [command, otherStore]);
  assert.throws(() => saveCommissionCheckpoint(scope, {...otherStore, requestId:command.requestId}));
  archiveCommissionCheckpoint(scope, command);
  assert.deepEqual(readCommissionCheckpoints(scope), [otherStore]);
  assert.deepEqual(readArchivedCommissionCheckpoints(scope), [command]);
  assert.deepEqual(readArchivedCommissionCheckpoints(other), []);
  restoreCommissionCheckpoint(scope, command);
  assert.deepEqual(readCommissionCheckpoints(scope), [command, otherStore]);
  assert.deepEqual(readArchivedCommissionCheckpoints(scope), []);
});

test('a maximum safe revision can be replayed or recorded as a no-op', () => {
  const final = {...command, revision:Number.MAX_SAFE_INTEGER};
  saveCommissionCheckpoint(scope, final);
  assert.deepEqual(readCommissionCheckpoints(scope), [final]);
});

test('moving or removing a checkpoint cannot manufacture or lose an intent', () => {
  assert.throws(() => archiveCommissionCheckpoint(scope, command));
  assert.throws(() => restoreCommissionCheckpoint(scope, command));
  saveCommissionCheckpoint(scope, command);
  assert.throws(() => archiveCommissionCheckpoint(scope, {...command, extra:true}));
  assert.throws(() => removeCommissionCheckpoint(scope, {...command, commissionBps:600}));
  const write = localStorage.setItem.bind(localStorage);
  localStorage.setItem = () => {};
  assert.throws(() => archiveCommissionCheckpoint(scope, command));
  localStorage.setItem = write;
  assert.deepEqual(readCommissionCheckpoints(scope), [command]);
  assert.deepEqual(readArchivedCommissionCheckpoints(scope), []);
});
