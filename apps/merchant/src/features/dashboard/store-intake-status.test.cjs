const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {storeIntakeStatus}=require(process.env.BTHWANI_CLIENT_TEST_OUTPUT
 ?path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/dashboard/store-intake-status.js')
 :'./store-intake-status.ts');
const profile={stage:'published'};
const available={acceptingOrders:true,scheduleEnabled:false,openNow:true,pickupEnabled:true,deliveryEnabled:false,serviceAreas:[]};
test('unknown data never implies readiness',()=>{
 assert.deepEqual(storeIntakeStatus(null,available),{actions:[],complete:false});
 assert.deepEqual(storeIntakeStatus(profile,null),{actions:[],complete:false});
 assert.deepEqual(storeIntakeStatus({stage:'draft'},null),{actions:['details'],complete:false});
 assert.deepEqual(storeIntakeStatus(null,{...available,acceptingOrders:false}),{actions:['operations'],complete:false});
});
test('independent blockers link to the appropriate settings',()=>{
 assert.deepEqual(storeIntakeStatus({stage:'draft'},{...available,acceptingOrders:false,scheduleEnabled:true,openNow:false,pickupEnabled:false}),{actions:[
  'details','operations','hours','delivery'
 ],complete:true});
 assert.deepEqual(storeIntakeStatus({stage:'submitted'},available),{actions:['review'],complete:true});
});
test('pickup or eligible delivery suffices for the method check',()=>{
 assert.deepEqual(storeIntakeStatus(profile,available),{actions:[],complete:true});
 assert.deepEqual(storeIntakeStatus(profile,{...available,pickupEnabled:false,deliveryEnabled:true,serviceAreas:[{}]}),{actions:[],complete:true});
 assert.deepEqual(storeIntakeStatus(profile,{...available,pickupEnabled:false,deliveryEnabled:true}),{actions:['delivery'],complete:true});
});
test('every intake fact combination reports only confirmed actions and requires both reads for readiness',()=>{
 const profiles=[null,{stage:'draft'},{stage:'submitted'},{stage:'published'}];
 const variants=[false,true];
 for(const p of profiles){
  for(const acceptingOrders of variants)for(const scheduleEnabled of variants)
   for(const openNow of variants)for(const pickupEnabled of variants)
    for(const deliveryEnabled of variants)for(const hasArea of variants){
     const a={acceptingOrders,scheduleEnabled,openNow,pickupEnabled,deliveryEnabled,serviceAreas:hasArea?[{}]:[]};
     const result=storeIntakeStatus(p,a);
     const expected=[
      ...(p?.stage==='draft'?['details']:[]),
      ...(p?.stage==='submitted'?['review']:[]),
      ...(!acceptingOrders?['operations']:[]),
      ...(scheduleEnabled&&!openNow?['hours']:[]),
      ...(!pickupEnabled&&(!deliveryEnabled||!hasArea)?['delivery']:[]),
     ];
     assert.deepEqual(result,{actions:expected,complete:p!==null});
    }
  const result=storeIntakeStatus(p,null);
  assert.deepEqual(result,{actions:p?.stage==='draft'?['details']:p?.stage==='submitted'?['review']:[],complete:false});
 }
 for(const a of [available,{...available,acceptingOrders:false},{...available,pickupEnabled:false}]){
  assert.equal(storeIntakeStatus(null,a).complete,false);
 }
});
