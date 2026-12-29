import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,nextResolve){
 if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))
  return nextResolve(`${specifier}.ts`,context);
 return nextResolve(specifier,context);
}});
const {orderAttentionOperations}=await import('./order-attention.ts');
const key='00000000-0000-4000-8000-000000000001';
const at='2026-12-29T00:00:00Z';
const rules={reminderSeconds:60,acceptEscalationSeconds:120,pickupEscalationSeconds:180};
const policy={...rules,version:7,publishedAt:at};
const notice={id:4,orderId:3,storeId:2,kind:'pickup_ready',policyVersion:null,dueAt:at,createdAt:at,read:false};
const escalation={id:5,orderId:3,storeId:2,kind:'accept_escalation',policyVersion:7,dueAt:at,createdAt:at,
 state:'open',active:true,resolvedAt:null,resolvedBy:null,reason:null};
function fixture(data,status=200){
 const calls=[];
 const request=async(path,options)=>{calls.push({path,options});return {data,response:{ok:status===200,status}}};
 return {calls,ops:orderAttentionOperations({api:{GET:request,POST:request},headers:()=>({}),writeHeaders:()=>({}),
  bounded:run=>run(new AbortController().signal)})};
}
test('policy publication validates bounds, identity, revision and exact receipt',async()=>{
 const input={requestId:key,expectedVersion:3,...rules};
 const f=fixture(policy);
 assert.deepEqual(await f.ops.publishOperatorOrderAttentionPolicy({},input),policy);
 assert.equal(f.calls[0].path,'/operator/commerce/order-attention-policy');
 for(const patch of [{reminderSeconds:59},{acceptEscalationSeconds:60},{requestId:'bad'},{expectedVersion:-1}])
  await assert.rejects(f.ops.publishOperatorOrderAttentionPolicy({},{...input,...patch}),{status:400});
 await assert.rejects(fixture({...policy,pickupEscalationSeconds:200}).ops.publishOperatorOrderAttentionPolicy({},input),{status:503});
 assert.equal(await fixture(null).ops.operatorOrderAttentionPolicy({}),null);
});
test('notice scope, cursor, state and resolution receipts are checked',async()=>{
 const f=fixture({items:[notice],more:false});
 assert.deepEqual(await f.ops.listCustomerOrderAttentionNotifications({},5),{items:[notice],more:false});
 await assert.rejects(f.ops.listMerchantOrderAttentionNotifications({},2),{status:503});
 await assert.rejects(f.ops.listCustomerOrderAttentionNotifications({},4),{status:503});
 await assert.rejects(fixture({...notice,read:false}).ops.readCustomerOrderAttentionNotification({},4),{status:503});
 assert.equal((await fixture({...notice,read:true}).ops.readCustomerOrderAttentionNotification({},4)).read,true);
 assert.deepEqual(await fixture({items:[escalation],more:false}).ops.listOperatorOrderAttention({}),{items:[escalation],more:false});
 const resolved={...escalation,state:'resolved',active:false,resolvedAt:at,resolvedBy:1,reason:'تمت المراجعة'};
 assert.deepEqual(await fixture(resolved).ops.resolveOperatorOrderAttention({},5,{requestId:key,reason:resolved.reason}),resolved);
 await assert.rejects(fixture(resolved).ops.resolveOperatorOrderAttention({},5,{requestId:key,reason:'سبب آخر'}),{status:503});
 await assert.rejects(fixture({},403).ops.readOperatorOrderAttention({},5),{status:403});
});
test('operator status distinguishes unconfigured orders and rejects inferred deadlines',async()=>{
 const status={orderId:3,policyVersion:null,eligibleAt:null,pickupReadyAt:null,reminderDueAt:null,
  acceptEscalationDueAt:null,pickupEscalationDueAt:null};
 assert.deepEqual(await fixture(status).ops.operatorOrderAttentionStatus({},3),status);
 await assert.rejects(fixture({...status,reminderDueAt:at}).ops.operatorOrderAttentionStatus({},3),{status:503});
 await assert.rejects(fixture({...status,orderId:4}).ops.operatorOrderAttentionStatus({},3),{status:503});
 await assert.rejects(fixture(status).ops.operatorOrderAttentionStatus({},0),{status:400});
});
