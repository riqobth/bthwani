import test from 'node:test';
import assert from 'node:assert/strict';
import {allowedRideClassVehicles} from './vehicle-policy-options.ts';

test('ride class eligibility requires both service and class permission', () => {
  const rules = {
    vehicleTypes: ['car', 'van'], documents: [], timeZone: 'Asia/Aden',
    rideClasses: {economy: ['car', 'bicycle'], comfort: ['van']},
  };
  assert.deepEqual(allowedRideClassVehicles(rules, 'economy'), ['car']);
  assert.deepEqual(allowedRideClassVehicles(rules, 'comfort'), ['van']);
  assert.deepEqual(allowedRideClassVehicles(rules, 'motorcycle'), []);
  assert.deepEqual(allowedRideClassVehicles({...rules, rideClasses: undefined}, 'economy'), []);
});
