import assert from 'node:assert/strict';
import test from 'node:test';
import {validAccessAndPins} from './access-location-validation.ts';

test('access notes and optional pins share the same validation for rides and parcels',()=>{
 const complete={pickupAccessNote:'بوابة',dropoffAccessNote:null,
  pickupLatitude:15,pickupLongitude:44,dropoffLatitude:-90,dropoffLongitude:180};
 assert.equal(validAccessAndPins(complete),true);
 assert.equal(validAccessAndPins(complete,true),true);
 assert.equal(validAccessAndPins({}),true);
 assert.equal(validAccessAndPins({},true),false);
 assert.equal(validAccessAndPins({...complete,pickupLatitude:null,pickupLongitude:null}),true);
 assert.equal(validAccessAndPins({...complete,pickupLatitude:null,pickupLongitude:null},true),false);
 for(const invalid of [
  {pickupLatitude:null}, {dropoffLongitude:181}, {pickupLatitude:NaN},
  {dropoffAccessNote:'x'.repeat(161)}, {pickupAccessNote:42},
 ])assert.equal(validAccessAndPins({...complete,...invalid}),false);
});
