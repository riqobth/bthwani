const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {stopLocationCollection}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/captain/src/features/delivery/stop-location.js'));

function fixture(fail=[]){
 const events=[];
 async function step(name){events.push(name);if(fail.includes(name))throw new Error(name);}
 return {events,operations:{
  markStopping:()=>step('mark'),stopNative:()=>step('native'),
  nativeStopped:()=>events.push('stopped'),clearRemote:()=>step('remote'),clearStorage:()=>step('erase')
 }};
}
test('persists stop before stopping and erases only after scoped remote confirmation',async()=>{
 const f=fixture();assert.equal(await stopLocationCollection(f.operations),true);
 assert.deepEqual(f.events,['mark','native','stopped','remote','erase','stopped']);
});
test('remote failure keeps the durable stop intent after local collection stops',async()=>{
 const f=fixture(['remote']);assert.equal(await stopLocationCollection(f.operations),false);
 assert.deepEqual(f.events,['mark','native','stopped','remote']);
});
test('local failures still attempt remote revocation and preserve recovery',async()=>{
 for(const failure of ['mark','native','erase']){
  const f=fixture([failure,'remote']);
  if(failure!=='erase')await assert.rejects(stopLocationCollection(f.operations),/location-stop/);
  else assert.equal(await stopLocationCollection(f.operations),false);
  assert.ok(f.events.includes('native'));assert.ok(f.events.includes('remote'));
  assert.ok(!f.events.includes('erase'));
 }
 const f=fixture(['erase']);await assert.rejects(stopLocationCollection(f.operations),/location-stop/);
});

const {startLocationCollection}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/captain/src/features/delivery/stop-location.js'));
test('starting persists intent first and recovers every uncertain step',async()=>{
 for(const failure of [null,'persist','remote','native','active']){
  const events=[];
  const step=name=>async()=>{events.push(name);if(name===failure)throw new Error(name)};
  const attempt=startLocationCollection({persistStarting:step('persist'),startRemote:step('remote'),
   startNative:step('native'),persistActive:step('active'),recover:step('recover')});
  if(failure)await assert.rejects(attempt);else await attempt;
  const expected=['persist','remote','native','active'];
  if(failure){expected.splice(expected.indexOf(failure)+1);if(failure!=='persist')expected.push('recover');}
  assert.deepEqual(events,expected);
 }
});
const {canRecoverLocation}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/captain/src/features/delivery/stop-location.js'));
test('recovery requires the original person or a current legacy task',()=>{
 assert.equal(canRecoverLocation(7,7,10,[]),true);
 assert.equal(canRecoverLocation(7,8,10,[10]),false);
 assert.equal(canRecoverLocation(undefined,8,10,[10]),true);
 assert.equal(canRecoverLocation(undefined,8,10,[]),false);
 assert.equal(canRecoverLocation(undefined,0,10,[10]),false);
});
