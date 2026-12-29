import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {orderSafetyOperations}=await import('./order-safety.ts');
const {createClientContext}=await import('../../client-context.ts');
const session={mode:'native',token:'test-token'};
const requestId='00000000-0000-4000-8000-000000000001';
const createdAt='2026-12-29T10:00:00Z';
const receipt={orderId:10,version:1,requestId,actorId:5,action:'hold',reason:'مراجعة',orderRevision:2,createdAt};
const escalation={id:3,orderId:10,version:1,reason:'مراجعة',createdAt,active:true,state:'open',resolvedAt:null,resolvedBy:null,resolution:null};
function fixture(data,status=200){
 const calls=[],context=createClientContext('https://api.example','https://identity.example','native');
 const call=method=>async(path,options)=>{calls.push({method,path,options});return {data,response:{ok:status===200,status}}};
 return {calls,ops:orderSafetyOperations({...context,api:{GET:call('GET'),POST:call('POST')}})};
}
test('participant reads contain no private reason and reject unexpected data',async()=>{
 const f=fixture({orderId:10,active:true});
 assert.deepEqual(await f.ops.participantOrderSafety(session,10),{orderId:10,active:true});
 assert.equal(f.calls[0].path,'/orders/{id}/safety/status');
 assert.equal(f.calls[0].options.cache,'no-store');
 await assert.rejects(fixture({orderId:10,active:true,reason:'private'}).ops.participantOrderSafety(session,10),{status:503});
});
test('operator receipt, state and replay are checked against the command',async()=>{
 const command={requestId,expectedVersion:0,action:'hold',reason:'مراجعة'};
 const f=fixture(receipt);
 assert.deepEqual(await f.ops.commandOperatorOrderSafety(session,10,command),receipt);
 assert.deepEqual(f.calls[0].options.body,command);
 const state={orderId:10,active:true,version:1,reviewed:false,receipt};
 assert.deepEqual(await fixture(state).ops.operatorOrderSafety(session,10),state);
 await assert.rejects(fixture({...state,active:false}).ops.operatorOrderSafety(session,10),{status:503});
 await assert.rejects(fixture({...receipt,reason:'other'}).ops.commandOperatorOrderSafety(session,10,command),{status:503});
 await assert.rejects(f.ops.commandOperatorOrderSafety(session,10,{...command,reason:' x '}),{status:400});
});
test('support queue and resolution preserve exact identities and state',async()=>{
 assert.deepEqual(await fixture({items:[escalation],more:false}).ops.listOperatorOrderSafety(session),{items:[escalation],more:false});
 assert.deepEqual(await fixture(escalation).ops.readOperatorOrderSafety(session,3),escalation);
 const resolved={...escalation,state:'resolved',resolvedAt:createdAt,resolvedBy:5,resolution:'تمت المراجعة'};
 assert.deepEqual(await fixture(resolved).ops.resolveOperatorOrderSafety(session,3,{requestId,reason:'تمت المراجعة'}),resolved);
 await assert.rejects(fixture({items:[escalation],more:false}).ops.listOperatorOrderSafety(session,'resolved'),{status:503});
 await assert.rejects(fixture(null,409).ops.readOperatorOrderSafety(session,3),{status:409});
});

test('participant batch preserves order and rejects invalid or incomplete results',async()=>{
 const f=fixture({items:[{orderId:20,active:false},{orderId:10,active:true}]});
 assert.deepEqual(await f.ops.participantOrderSafetyBatch(session,[20,10]),[
  {orderId:20,active:false},{orderId:10,active:true}]);
 assert.equal(f.calls[0].path,'/me/order-safety/status');
 assert.equal(f.calls[0].options.cache,'no-store');
 assert.deepEqual(f.calls[0].options.body,{orderIds:[20,10]});
 for(const ids of [[],[0],[10,10],Array.from({length:51},(_,i)=>i+1),[1.1]]){
  await assert.rejects(f.ops.participantOrderSafetyBatch(session,ids),{status:400});
 }
 for(const data of [{items:[]},{items:[{orderId:10,active:true},{orderId:20,active:false}]},
  {items:[{orderId:20,active:false,reason:'private'},{orderId:10,active:true}]}]){
  await assert.rejects(fixture(data).ops.participantOrderSafetyBatch(session,[20,10]),{status:503});
 }
 await assert.rejects(fixture(null,404).ops.participantOrderSafetyBatch(session,[20,10]),{status:404});
});
