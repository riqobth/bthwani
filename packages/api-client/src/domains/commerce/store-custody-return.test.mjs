import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {storeCustodyReturnOperations}=await import('./store-custody-return.ts');
const {createClientContext}=await import('../../client-context.ts');
const {parseTasks}=await import('../fulfillment/fulfillment-validation.ts');
const session={mode:'native',token:'test-token'};
const requestId='00000000-0000-4000-8000-000000000001';
const receipt={orderId:10,storeId:3,revision:4,requestId,action:'request',actorId:9,reason:'إرجاع',createdAt:'2026-12-29T10:00:00Z'};
function fixture(data,status=200){
 const calls=[],context=createClientContext('https://api.example','https://identity.example','native');
 const call=method=>async(path,options)=>{calls.push({method,path,options});return {data,response:{ok:status===200,status}}};
 return {calls,ops:storeCustodyReturnOperations({...context,api:{GET:call('GET'),POST:call('POST')}})};
}
test('custody evidence and commands retain identities and reject mismatches',async()=>{
 const state={orderId:10,revision:4,state:'requested',request:receipt,confirmation:null};
 const f=fixture(state);
 assert.deepEqual(await f.ops.merchantStoreCustodyReturn(session,3,10),state);
 assert.equal(f.calls[0].options.cache,'no-store');
 await assert.rejects(fixture(state).ops.merchantStoreCustodyReturn(session,4,10),{status:503});
 await assert.rejects(fixture({...state,state:'returned'}).ops.captainStoreCustodyReturn(session,10),{status:503});
 const command={requestId,expectedRevision:3,action:'request',reason:'إرجاع'};
 assert.deepEqual(await fixture(receipt).ops.commandCaptainStoreCustodyReturn(session,10,command),receipt);
 await assert.rejects(fixture({...receipt,revision:5}).ops.commandCaptainStoreCustodyReturn(session,10,command),{status:503});
 await assert.rejects(f.ops.commandMerchantStoreCustodyReturn(session,3,10,command),{status:400});
 await assert.rejects(fixture(null,409).ops.captainStoreCustodyReturn(session,10),{status:409});
});
test('held Captain custody exposes return location without recipient or handoff code',()=>{
 const task={orderId:10,storeId:3,revision:'4',stage:'picked_up',custodyReturnAvailable:true,
  pickupLocation:{name:'متجر',city:'الرياض',address:'شارع المتجر'}};
 assert.equal(parseTasks([task])[0].custodyReturnAvailable,true);
 assert.throws(()=>parseTasks([{...task,handoffCode:'12345678'}]),{status:503});
 assert.throws(()=>parseTasks([{...task,custodyReturnAvailable:false}]),{status:503});
 assert.throws(()=>parseTasks([{orderId:10,storeId:3,revision:'4',stage:'picked_up'}]),{status:503});
});
