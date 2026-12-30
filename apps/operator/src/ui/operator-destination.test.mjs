import test from 'node:test';
import assert from 'node:assert/strict';
import {operatorDestination} from './operator-destination.ts';

test('policy links open the owning workspace and retain Store scope', () => {
  assert.equal(operatorDestination('stores',undefined,undefined,undefined,'staff-policy'), '/stores?view=staff-policy');
  assert.equal(operatorDestination('stores',undefined,undefined,undefined,'delivery-threshold-policy'), '/stores?view=delivery-threshold-policy');
  assert.equal(operatorDestination('logistics', undefined, undefined, undefined, 'service-conditions'), '/logistics?view=service-conditions');
  assert.equal(operatorDestination('order-monitor', undefined, undefined, undefined, 'order-conditions'), '/order-monitor?view=order-conditions');
  assert.equal(operatorDestination('order-monitor', undefined, undefined, undefined, 'cancellation-conditions'), '/order-monitor?view=cancellation-conditions');
  assert.equal(operatorDestination('ledger', undefined, 42, undefined, 'commissions'), '/ledger?view=commissions&storeId=42');
  assert.equal(operatorDestination('ledger', undefined, undefined, undefined, 'synthetic-delivery-funding'), '/ledger?view=synthetic-delivery-funding');
  assert.equal(operatorDestination('ledger', undefined, 42, undefined, 'delivery-funding'), '/ledger?view=delivery-funding&storeId=42');
  assert.equal(operatorDestination('ledger', undefined, undefined, undefined, 'commissions'), '/ledger?view=commissions');
  assert.equal(operatorDestination('ledger', undefined, 42), '/ledger?storeId=42');
});
