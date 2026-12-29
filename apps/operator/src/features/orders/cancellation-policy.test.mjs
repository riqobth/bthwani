import test from 'node:test';
import assert from 'node:assert/strict';
import {
  matchesCancellationReceipt, removeCancellationCommand, saveCancellationCommand,
  savedCancellationCommands, validCancellationCommand,
} from './cancellation-policy.ts';

const command = {
  requestId:'90c15bdf-b86d-44ce-a21e-f393c6843be6', expectedVersion:4,
  customerPending:true, customerAccepted:false, customerReady:false, merchantRejectPending:true,
};
function storage() {
  const values = new Map();
  return {
    get length(){return values.size},
    key(i){return [...values.keys()][i] ?? null},
    getItem(key){return values.get(key) ?? null},
    setItem(key,value){values.set(key,value)},
    removeItem(key){values.delete(key)},
  };
}

test('receipts require matching choices and a newer version, allowing sequence gaps', () => {
  assert.equal(validCancellationCommand(command), true);
  assert.equal(validCancellationCommand({...command, customerReady:undefined}), false);
  assert.equal(validCancellationCommand({...command, expectedVersion:-1}), false);
  assert.equal(matchesCancellationReceipt(command, {...command, version:9}), true);
  assert.equal(matchesCancellationReceipt(command, {...command, version:4}), false);
  assert.equal(matchesCancellationReceipt(command, {...command, version:9, customerReady:true}), false);
});

test('unknown writes remain scoped and block a different command until resolved', () => {
  globalThis.localStorage = storage();
  saveCancellationCommand('account-a', command);
  assert.deepEqual(savedCancellationCommands('account-b'), []);
  assert.deepEqual(savedCancellationCommands('account-a'), [command]);
  saveCancellationCommand('account-a', command);
  assert.throws(() => saveCancellationCommand('account-a', {...command, customerReady:true}));
  assert.throws(() => removeCancellationCommand('account-a', {...command, customerReady:true}));
  removeCancellationCommand('account-a', command);
  assert.deepEqual(savedCancellationCommands('account-a'), []);
});

test('malformed or unavailable checkpoints prevent sending', () => {
  globalThis.localStorage = storage();
  localStorage.setItem('bthwani.store-cancellation.v1.account-a.bad', '{}');
  assert.throws(() => saveCancellationCommand('account-a', command));
  globalThis.localStorage = {...storage(), setItem(){throw new Error('Storage unavailable')}};
  assert.throws(() => saveCancellationCommand('account-a', command));
});
