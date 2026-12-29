import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {deliveryTrackingOperations}=await import('./delivery-tracking.ts');
const {createClientContext}=await import('../../client-context.ts');
const session={mode:'native',token:'test-token'},token='ab'.repeat(32);
const expiresAt='2099-01-01T00:00:00Z';
function fixture(data,status=200){
 const calls=[],context=createClientContext('https://api.example','https://identity.example','native');
 const call=method=>async(path,options)=>{calls.push({method,path,options});return {data,response:{ok:status===200,status}}};
 return {calls,ops:deliveryTrackingOperations({...context,api:{GET:call('GET'),PUT:call('PUT'),POST:call('POST')}})};
}
test('tracking writes retain the original version and validate receipts',async()=>{
 const state={version:1,expiresAt,active:true},input={expectedVersion:0,action:'create',token};
 const f=fixture(state);
 assert.deepEqual(await f.ops.changeCustomerDeliveryTracking(session,10,input),state);
 assert.deepEqual(f.calls[0].options.body,input);
 assert.equal(f.calls[0].options.cache,'no-store');
 await assert.rejects(fixture({...state,version:2}).ops.changeCustomerDeliveryTracking(session,10,input),{status:503});
 await assert.rejects(f.ops.changeCustomerDeliveryTracking(session,10,{...input,token:'bad'}),{status:400});
 await assert.rejects(f.ops.changeCustomerDeliveryTracking(session,10,{expectedVersion:0,action:'revoke',token}),{status:400});
 await assert.rejects(fixture(null,409).ops.changeCustomerDeliveryTracking(session,10,input),{status:409});
});
test('public reads accept only the minimal current projection',async()=>{
 const data={stage:'in_transit',expiresAt},f=fixture(data);
 assert.deepEqual(await f.ops.publicDeliveryTracking(token),data);
 assert.equal(f.calls[0].path,'/public/delivery-tracking');
 assert.deepEqual(f.calls[0].options.body,{token});
 for(const v of [{...data,address:'private'},{...data,stage:'unknown'},{...data,expiresAt:'2000-01-01T00:00:00Z'}]){
  await assert.rejects(fixture(v).ops.publicDeliveryTracking(token),{status:404});
 }
 await assert.rejects(f.ops.publicDeliveryTracking('bad'),{status:404});
});
