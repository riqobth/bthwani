import assert from 'node:assert/strict';
import test from 'node:test';
import {freshDevicePosition} from './device-position-types.ts';

const point={latitude:15.3,longitude:44.2};
const now=100000;
test('position snapshots require valid coordinates, accuracy and a recent device timestamp',()=>{
 const snapshot={point,timestamp:now,accuracy:12};
 assert.equal(freshDevicePosition(snapshot,now),true);
 assert.equal(freshDevicePosition({...snapshot,accuracy:null},now+60000),true);
 assert.equal(freshDevicePosition(snapshot,now+60001),false);
 assert.equal(freshDevicePosition({...snapshot,timestamp:now+5001},now),false);
 for(const invalid of [
  {...snapshot,point:{latitude:91,longitude:0}},
  {...snapshot,point:{latitude:0,longitude:NaN}},
  {...snapshot,timestamp:0},
  {...snapshot,accuracy:-1},
 ])assert.equal(freshDevicePosition(invalid,now),false);
});
