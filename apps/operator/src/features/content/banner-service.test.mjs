import assert from 'node:assert/strict';
import test from 'node:test';
import { bannerServices } from './banner-service.ts';

test('keeps placement and destination associations independent', () => {
  assert.deepEqual(bannerServices({ placement: 'discovery', destination: { kind: 'rides' } }), ['rides']);
  assert.deepEqual(bannerServices({ placement: 'discovery', destination: { kind: 'market' } }), ['classifieds']);
  assert.deepEqual(bannerServices({ placement: 'discovery_offers', destination: { kind: 'store', storeId: 1 } }), ['shopping']);
  assert.deepEqual(bannerServices({ placement: 'reservations', destination: { kind: 'none' } }), ['reservations']);
  assert.deepEqual(bannerServices({ placement: 'discovery', destination: { kind: 'reservations' } }), ['reservations']);
  assert.deepEqual(bannerServices({ placement: 'discovery', destination: { kind: 'none' } }), []);
  assert.deepEqual(bannerServices({ placement: 'discovery', destination: { kind: 'parcels' } }), []);
});
