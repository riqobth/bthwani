import assert from 'node:assert/strict';
import test from 'node:test';
import { closeAndReadCheckout } from './close-checkout.ts';

test('reads the receipt only after closing the attempt', async () => {
 const calls = [];
 const result = await closeAndReadCheckout(
  async () => { calls.push('close'); },
  async () => { calls.push('read'); return { id: 17 }; },
 );
 assert.deepEqual(calls, ['close', 'read']);
 assert.deepEqual(result, { verified: true, receipt: { id: 17 } });
});

test('an unverified receipt is distinct from an absent order', async () => {
 const close = async () => {};
 assert.deepEqual(await closeAndReadCheckout(close, async () => null), { verified: true, receipt: null });
 assert.deepEqual(await closeAndReadCheckout(close, async () => { throw Error('offline'); }),
  { verified: false, receipt: null });
});

test('a failed closure never reads the receipt', async () => {
 let read = false;
 await assert.rejects(closeAndReadCheckout(async () => { throw Error('unknown'); },
  async () => { read = true; return null; }), /unknown/);
 assert.equal(read, false);
});
