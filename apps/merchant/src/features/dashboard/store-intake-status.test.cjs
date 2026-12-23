const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {storeIntakeStatus}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/dashboard/store-intake-status.js'));
const profile={stage:'published'};
const available={acceptingOrders:true,scheduleEnabled:false,openNow:true,pickupEnabled:true,deliveryEnabled:false,serviceAreas:[]};
test('unknown data never implies readiness',()=>{
 assert.equal(storeIntakeStatus(null,available),null);
 assert.equal(storeIntakeStatus(profile,null),null);
});
test('independent blockers link to the appropriate settings',()=>{
 assert.deepEqual(storeIntakeStatus({stage:'draft'},{...available,acceptingOrders:false,scheduleEnabled:true,openNow:false,pickupEnabled:false}),[
  'details','operations','hours','delivery'
 ]);
 assert.deepEqual(storeIntakeStatus({stage:'submitted'},available),['review']);
});
test('pickup or eligible delivery suffices for the method check',()=>{
 assert.deepEqual(storeIntakeStatus(profile,available),[]);
 assert.deepEqual(storeIntakeStatus(profile,{...available,pickupEnabled:false,deliveryEnabled:true,serviceAreas:[{}]}),[]);
 assert.deepEqual(storeIntakeStatus(profile,{...available,pickupEnabled:false,deliveryEnabled:true}),['delivery']);
});
