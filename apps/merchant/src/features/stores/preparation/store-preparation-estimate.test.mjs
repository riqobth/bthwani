import assert from 'node:assert/strict';
import test from 'node:test';
import { maxPreparationMinutes, validPreparationCommand } from './store-preparation-estimate.ts';

const command = { requestId: '00000000-0000-4000-8000-000000000001', revision: '0', minutes: 15 };

test('preparation estimates accept PostgreSQL integers and explicit removal', () => {
  for (const minutes of [null, 1, 15, maxPreparationMinutes]) {
    assert.equal(validPreparationCommand({ ...command, minutes }), true);
  }
  assert.equal(validPreparationCommand({ ...command, revision: '9007199254740990' }), true);
});

test('recovery rejects malformed or unsafe commands', () => {
  for (const patch of [
    { requestId: 'bad' }, { requestId: '00000000-0000-0000-0000-000000000000' },
    { revision: '01' }, { revision: '-1' }, { revision: '9007199254740991' },
    { minutes: 0 }, { minutes: -1 }, { minutes: 1.5 }, { minutes: '15' },
    { minutes: maxPreparationMinutes + 1 }, { minutes: undefined }, { extra: true },
  ]) assert.equal(validPreparationCommand({ ...command, ...patch }), false);
  assert.equal(validPreparationCommand(null), false);
});
