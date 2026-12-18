const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {stopLocationCollection}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/captain/src/features/delivery/stop-location.js'));

function fixture(fail){
 const events=[];
 async function step(name){events.push(name);if(name===fail)throw new Error(name);}
 return {events,operations:{
  clearStorage:()=>step('storage'),stopNative:()=>step('native'),
  nativeStopped:()=>events.push('stopped'),clearRemote:()=>step('remote')
 }};
}
test('stops native collection and clears remote state',async()=>{
 const f=fixture();await stopLocationCollection(f.operations);
 assert.deepEqual(f.events,['storage','native','stopped','remote']);
});
test('local failures are reported after attempting remaining cleanup',async()=>{
 for(const failure of ['storage','native']){
  const f=fixture(failure);
  await assert.rejects(stopLocationCollection(f.operations),/location-stop/);
  assert.deepEqual(f.events,['storage','native','remote']);
 }
});
test('remote outage cannot prevent stopping local collection',async()=>{
 const f=fixture('remote');await stopLocationCollection(f.operations);
 assert.deepEqual(f.events,['storage','native','stopped','remote']);
});
