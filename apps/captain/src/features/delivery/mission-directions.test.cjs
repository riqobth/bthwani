const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {missionDestination,directionsUrl}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/captain/src/features/delivery/mission-directions.js'));
test('directions use only the authorized stage address and exclude recipient identity',()=>{
 const task={pickupLocation:{address:'شارع A & B',city:'صنعاء',name:'Store'},deliveryDestination:{address:'شارع C',serviceAreaName:'المنطقة',cityName:'عدن',recipientName:'Private'}};
 assert.equal(missionDestination({...task,stage:'authorized'}),'شارع A & B، صنعاء');
 const pinned={...task,deliveryDestination:{...task.deliveryDestination,latitude:15.3,longitude:44.2}};
 assert.equal(missionDestination({...pinned,stage:'picked_up'}),'15.3,44.2');
 assert.equal(missionDestination({...pinned,stage:'offered'}),undefined);
 assert.equal(missionDestination({...pinned,stage:'authorized'}),'شارع A & B، صنعاء');
 const destination=missionDestination({...task,stage:'picked_up'});
 assert.equal(destination,'شارع C، المنطقة، عدن');
 const url=new URL(directionsUrl(destination));
 assert.equal(url.origin,'https://www.google.com');
 assert.equal(url.searchParams.get('destination'),destination);
 assert.equal(url.searchParams.get('api'),'1');
 assert.equal(url.href.includes('Private'),false);
 for(const stage of ['offered','assigned','delivered','expired'])
  assert.equal(missionDestination({...task,stage}),undefined);
 assert.equal(missionDestination({stage:'authorized'}),undefined);
});
