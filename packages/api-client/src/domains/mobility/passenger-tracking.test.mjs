import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {passengerTrackingOperations}=await import('./passenger-tracking.ts');
const {createClientContext}=await import('../../client-context.ts');
const session={mode:'native',token:'test-token'},token='ab'.repeat(32),expiresAt='2099-01-01T00:00:00Z';
function fixture(data,status=200){
 const calls=[],context=createClientContext('https://api.example','https://identity.example','native');
 const call=method=>async(path,options)=>{calls.push({method,path,options});return {data,response:{ok:status===200,status}}};
 return {calls,ops:passengerTrackingOperations({...context,api:{GET:call('GET'),PUT:call('PUT'),POST:call('POST')}})};
}
test('consent binds the reviewed ride and rejects mismatched receipts',async()=>{
 const state={version:1,expiresAt,active:true};
 const input={action:'create',expectedVersion:0,token,rideRevision:4,pickupAddress:'A',dropoffAddress:'B',intermediateAddress:'S'};
 const f=fixture(state);
 assert.deepEqual(await f.ops.changeCustomerPassengerRideTracking(session,1,input),state);
 assert.deepEqual(f.calls[0].options.body,input);
 assert.equal(f.calls[0].options.cache,'no-store');
 await assert.rejects(f.ops.changeCustomerPassengerRideTracking(session,1,{...input,rideRevision:0}),{status:400});
 await assert.rejects(fixture({...state,version:2}).ops.changeCustomerPassengerRideTracking(session,1,input),{status:503});
 await assert.rejects(fixture(null,409).ops.changeCustomerPassengerRideTracking(session,1,input),{status:409});
});
test('public projection excludes private data and trusts server validity across clock skew',async()=>{
 const data={status:'in_progress',pickupAddress:'A',dropoffAddress:'B',intermediateAddress:'S',expiresAt},f=fixture(data);
 assert.deepEqual(await f.ops.publicPassengerRideTracking(token),data);
 assert.equal(f.calls[0].path,'/public/passenger-ride-tracking');
 const skewed={...data,expiresAt:'2000-01-01T00:00:00Z'};
 assert.deepEqual(await fixture(skewed).ops.publicPassengerRideTracking(token),skewed);
 await assert.rejects(fixture(null,404).ops.publicPassengerRideTracking(token),{status:404});
 for(const bad of [{...data,price:10},{...data,status:'completed'},{...data,expiresAt:'invalid'},{...data,pickupAddress:''},{...data,intermediateAddress:''}]){
  await assert.rejects(fixture(bad).ops.publicPassengerRideTracking(token),{status:404});
 }
 await assert.rejects(f.ops.publicPassengerRideTracking('bad'),{status:404});
});
