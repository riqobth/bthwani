import assert from 'node:assert/strict';
import test from 'node:test';
import {captainSafetyLocationLink} from './captain-safety-location.ts';

test('sharing contains only the fresh rounded position',()=>{
 const snapshot={point:{latitude:15.3694123,longitude:44.1911234},timestamp:100000,accuracy:8};
 const link=captainSafetyLocationLink(snapshot,100000);
 assert.equal(link,'https://www.openstreetmap.org/?mlat=15.36941&mlon=44.19112#map=17/15.36941/44.19112');
 assert.equal(captainSafetyLocationLink(snapshot,160001),undefined);
});
