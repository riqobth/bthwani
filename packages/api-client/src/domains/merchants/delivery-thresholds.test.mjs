import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,nextResolve){
 if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))
  return nextResolve(`${specifier}.ts`,context);
 return nextResolve(specifier,context);
}});
const {deliveryThresholdOperations}=await import('./delivery-thresholds.ts');
const policy={version:2,allowStoreMinimum:true,allowStoreFreeThreshold:false};
const state={storeId:4,version:3,platformVersion:2,allowStoreMinimum:true,allowStoreFreeThreshold:false,
 currency:'SAR',minimumMinor:1000,freeThresholdMinor:2500,effectiveMinimumMinor:1000,effectiveFreeThresholdMinor:null};
const command={requestId:'00000000-0000-4000-8000-000000000001',expectedVersion:2,expectedPlatformVersion:2,
 currency:'SAR',minimumMinor:1000,freeThresholdMinor:2500};
function fixture(data,status=200){
 const calls=[];
 const request=async(path,options)=>{calls.push({path,options});return {data,response:{ok:status===200,status}}};
 return {calls,ops:deliveryThresholdOperations({api:{GET:request,POST:request,PUT:request},
  headers:()=>({}),writeHeaders:()=>({}),bounded:run=>run(new AbortController().signal)})};
}
test('policy publication requires valid input and matching receipt',async()=>{
 assert.deepEqual(await fixture(policy).ops.operatorDeliveryThresholdPolicy({}),policy);
 const input={requestId:command.requestId,expectedVersion:1,allowStoreMinimum:true,allowStoreFreeThreshold:false};
 assert.deepEqual(await fixture(policy).ops.publishOperatorDeliveryThresholdPolicy({},input),policy);
 await assert.rejects(fixture(policy).ops.publishOperatorDeliveryThresholdPolicy({},{...input,requestId:'bad'}),{status:400});
 await assert.rejects(fixture({...policy,allowStoreMinimum:false}).ops.publishOperatorDeliveryThresholdPolicy({},input),{status:503});
 await assert.rejects(fixture({...policy,version:0}).ops.operatorDeliveryThresholdPolicy({}),{status:503});
});
test('Store read and save validate scope, amounts and current effective policy',async()=>{
 const f=fixture(state);
 assert.deepEqual(await f.ops.storeDeliveryThresholds({},4),state);
 assert.deepEqual(await f.ops.saveStoreDeliveryThresholds({},4,command),state);
 assert.equal(f.calls[1].path,'/stores/{id}/delivery-thresholds');
 for(const patch of [{minimumMinor:-1},{currency:null},{expectedPlatformVersion:-1},{requestId:'bad'}])
  await assert.rejects(f.ops.saveStoreDeliveryThresholds({},4,{...command,...patch}),{status:400});
 for(const patch of [{storeId:5},{effectiveFreeThresholdMinor:2500},{currency:null},{version:0}])
  await assert.rejects(fixture({...state,...patch}).ops.storeDeliveryThresholds({},4),{status:503});
 await assert.rejects(fixture(state,409).ops.storeDeliveryThresholds({},4),{status:409});
});
test('revoked and re-enabled settings may await Store reconfirmation',async()=>{
 const stale={...state,effectiveMinimumMinor:null};
 assert.deepEqual(await fixture(stale).ops.storeDeliveryThresholds({},4),stale);
 await assert.rejects(fixture({...state,effectiveMinimumMinor:999}).ops.storeDeliveryThresholds({},4),{status:503});
 await assert.rejects(fixture({...state,platformVersion:0}).ops.storeDeliveryThresholds({},4),{status:503});
});
