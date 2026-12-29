import assert from 'node:assert/strict';
import test from 'node:test';
import { sameContact, validBusinessNumber, validContactCommand } from './store-business-contact.ts';

const command = {
  requestId: '00000000-0000-4000-8000-000000000001',
  revision: '0', contactOnly: true, phone: '+967123456789', whatsapp: null,
};

test('business numbers are independent optional E.164 values', () => {
  for (const number of [null, '+12345678', '+967123456789', '+123456789012345']) {
    assert.equal(validBusinessNumber(number), true);
  }
  for (const number of ['', '967123456789', '+012345678', '+1234567', '+1234567890123456', '+967 123456789']) {
    assert.equal(validBusinessNumber(number), false);
  }
  assert.equal(validContactCommand(command), true);
  assert.equal(validContactCommand({ ...command, phone: null, whatsapp: null }), true);
  assert.equal(validContactCommand({ ...command, contactOnly: false, whatsapp: '+967123456789' }), true);
});

test('recovery commands require complete, canonical, bounded values', () => {
  for (const patch of [
    { requestId: 'bad' }, { requestId: '00000000-0000-0000-0000-000000000000' },
    { revision: '01' }, { revision: '-1' }, { revision: '9007199254740991' },
    { contactOnly: undefined }, { phone: undefined }, { whatsapp: '+0' }, { extra: true },
  ]) assert.equal(validContactCommand({ ...command, ...patch }), false);
  assert.equal(validContactCommand({ ...command, revision: '9007199254740990' }), true);
  assert.equal(validContactCommand(null), false);
});

test('contact changes include mode and independent revocations', () => {
  assert.equal(sameContact(command, { ...command }), true);
  for (const patch of [{ contactOnly: false }, { phone: null }, { whatsapp: '+12345678' }]) {
    assert.equal(sameContact(command, { ...command, ...patch }), false);
  }
});
