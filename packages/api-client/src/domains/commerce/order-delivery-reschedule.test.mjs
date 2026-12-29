import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,nextResolve){
 if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))
  return nextResolve(specifier+'.ts',context);
 return nextResolve(specifier,context);
}});
const {orderDeliveryRescheduleOperations}=await import('./order-delivery-reschedule.ts');

const key='11111111-1111-4111-8111-111111111111';
const proposal={
 proposalId:key,orderId:7,expectedRevision:'4',
 originalWindowStart:'2026-12-30T10:00:00Z',originalWindowEnd:'2026-12-30T11:00:00Z',
 proposedWindowStart:'2026-12-30T13:00:00Z',proposedWindowEnd:'2026-12-30T14:00:00Z',
 feeDeltaMinor:500,currency:'SAR',reason:'تأخر بسبب الازدحام',
 requiresDeliveryCoordination:true,deliveryCoordinated:true,coordinationNote:'وافق المندوب',
 rejectionPath:null,resultRevision:null,state:'pending',
};
function fixture(data,status=200){
 const calls=[];
 const request=async(...args)=>{calls.push(args);return {data,response:{ok:status===200,status}}};
 return {calls,ops:orderDeliveryRescheduleOperations({api:{GET:request,POST:request},writeHeaders:()=>({}),bounded:f=>f(undefined)})};
}

test('reads scoped reschedule proposal and permits null',async()=>{
 const f=fixture(proposal);
 assert.deepEqual(await f.ops.readOrderDeliveryReschedule({},7),proposal);
 assert.equal(f.calls[0][0],'/orders/{id}/delivery-reschedule/proposal');
 assert.equal(await fixture(null).ops.readStoreOrderDeliveryReschedule({},3,7),null);
});

test('rejects invalid reschedule responses',async()=>{
 for(const patch of [
  {orderId:8},
  {proposedWindowEnd:'2026-12-30T12:00:00Z'},
  {originalWindowEnd:null},
  {state:'accepted'},
  {state:'rejected',resultRevision:'4',rejectionPath:null},
  {state:'rejected',resultRevision:'4',rejectionPath:'invalid'},
  {expectedRevision:'04'},
  {currency:'sar'},
 ]){
  await assert.rejects(fixture({...proposal,...patch}).ops.readOrderDeliveryReschedule({},7),{status:503});
 }
});

test('validates propose, coordinate, and decide calls',async()=>{
 const proposeInput={
  requestId:key,expectedRevision:'4',
  proposedWindowStart:'2026-12-30T13:00:00Z',proposedWindowEnd:'2026-12-30T14:00:00Z',
  feeDeltaMinor:500,reason:'تأخر بسبب الازدحام',
 };
 assert.deepEqual(await fixture(proposal).ops.proposeStoreOrderDeliveryReschedule({},3,7,proposeInput),proposal);
 await assert.rejects(fixture(proposal).ops.proposeStoreOrderDeliveryReschedule({},3,7,{
  ...proposeInput,proposedWindowEnd:'2026-12-30T12:00:00Z',
 }),{status:400});

 const coordInput={requestId:key,expectedRevision:'4',proposalId:key,confirmed:true,note:'وافق المندوب'};
 assert.deepEqual(await fixture(proposal).ops.coordinateOrderDeliveryReschedule({},3,7,coordInput),proposal);

 const decision={requestId:key,expectedRevision:'4',proposalId:key,accept:true,acceptFeeDelta:true};
 const accepted={...proposal,state:'accepted',resultRevision:'5'};
 assert.deepEqual(await fixture(accepted).ops.decideOrderDeliveryReschedule({},7,decision),accepted);
 await assert.rejects(fixture(proposal).ops.decideOrderDeliveryReschedule({},7,decision),{status:503});
 await assert.rejects(fixture({},409).ops.decideOrderDeliveryReschedule({},7,decision),{status:409});

 const rejected={...proposal,state:'rejected',resultRevision:'4',rejectionPath:'cancellation_policy'};
 assert.deepEqual(await fixture(rejected).ops.decideOrderDeliveryReschedule({},7,{...decision,accept:false,acceptFeeDelta:false}),rejected);
});
