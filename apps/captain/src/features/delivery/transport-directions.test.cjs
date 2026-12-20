const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { rideDestination, parcelDestination } = require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/captain/src/features/delivery/transport-directions.js'));

test('transport directions contain only the next authorized address', () => {
  const ride = { pickupAddress: 'انطلاق', dropoffAddress: 'وصول', customerPersonId: 7 };
  assert.equal(rideDestination({ ...ride, status: 'assigned' }), 'انطلاق');
  assert.equal(rideDestination({ ...ride, status: 'arrived' }), 'انطلاق');
  assert.equal(rideDestination({ ...ride, status: 'in_progress' }), 'وصول');
  for (const status of ['requested', 'completed', 'cancelled'])
    assert.equal(rideDestination({ ...ride, status }), undefined);
  assert.equal(rideDestination({ status: 'requested', pickupAreaId: 1 }), undefined);
  const parcel = { ...ride, recipientName: 'خاص' };
  assert.equal(parcelDestination({ ...parcel, status: 'accepted' }), 'انطلاق');
  assert.equal(parcelDestination({ ...parcel, status: 'in_transit' }), 'وصول');
  for (const status of ['requested', 'quoted', 'delivered', 'cancelled'])
    assert.equal(parcelDestination({ ...parcel, status }), undefined);
  assert.equal(parcelDestination({ status: 'quoted', pickupAreaId: 1 }), undefined);
});
