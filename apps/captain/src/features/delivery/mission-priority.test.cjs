const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {offerSecondsLeft,prioritizeMissions}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/captain/src/features/delivery/mission-priority.js'));
test('preserves server priority and hides expired offers without mutating tasks',()=>{
 const tasks=[
  {orderId:2,stage:'picked_up'},{orderId:3,stage:'authorized'},{orderId:4,stage:'assigned'},
  {orderId:6,stage:'offered',offerSeconds:2},{orderId:7,stage:'offered',offerSeconds:12},
  {orderId:8,stage:'offered',offerSeconds:60},
 ];
 const original=structuredClone(tasks);
 assert.deepEqual(prioritizeMissions(tasks,1000,61000,4000).map(t=>t.orderId),[2,3,4,7,8]);
 assert.deepEqual(tasks,original);
 assert.equal(offerSecondsLeft(tasks[5],1000,10000,9500),1);
 assert.equal(offerSecondsLeft(tasks[5],1000,10000,10000),0);
 assert.deepEqual(prioritizeMissions(tasks,1000,10000,10000).map(t=>t.orderId),[2,3,4]);
});
