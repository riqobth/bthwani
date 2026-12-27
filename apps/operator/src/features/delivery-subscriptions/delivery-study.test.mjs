import assert from 'node:assert/strict';
import test from 'node:test';
import {cancelDeliveryPlan,deliveryBreakEven,estimateDelivery,renewDeliveryPlan,startDeliveryPlan,useDeliveryPlan} from './delivery-study.ts';

const plan={price:1200,fee:400,cost:250,included:4,durationDays:30,minimumSubtotal:500,storeIds:['store-1']};

test('delivery estimates cap coverage and calculate break-even within the plan',()=>{
  assert.deepEqual(estimateDelivery({...plan,used:7}),{covered:4,savings:400,margin:200,maximumCost:1000});
  assert.equal(deliveryBreakEven(1200,400,4),3);
  assert.equal(deliveryBreakEven(1700,400,4),null);
  assert.equal(deliveryBreakEven(0,0,4),0);
  assert.equal(deliveryBreakEven(1,0,4),null);
  assert.throws(()=>estimateDelivery({...plan,used:-1}));
});

test('consent and eligibility are required and accepted terms are snapshotted',()=>{
  assert.throws(()=>startDeliveryPlan(plan,false,0));
  const input={...plan,storeIds:[...plan.storeIds]};
  const sub=startDeliveryPlan(input,true,2,true);
  input.storeIds[0]='other';
  assert.deepEqual(sub.plan.storeIds,['store-1']);
  assert.throws(()=>useDeliveryPlan(sub,'o1',3,true,{storeId:'other',subtotal:500}));
  assert.throws(()=>useDeliveryPlan(sub,'o1',3,true,{storeId:'store-1',subtotal:499}));
  assert.throws(()=>useDeliveryPlan(sub,'o1',3,false,{storeId:'store-1',subtotal:500}));
  const used=useDeliveryPlan(sub,'o1',3,true,{storeId:'store-1',subtotal:500});
  assert.deepEqual(useDeliveryPlan(used,'o1',3,true,{storeId:'store-1',subtotal:500}).orders,['o1']);
  assert.throws(()=>useDeliveryPlan(used,'o2',32,true,{storeId:'store-1',subtotal:500}));
});

test('cancellation retains the current term and prevents renewal',()=>{
  const sub=startDeliveryPlan(plan,true,0,true);
  const cancelled=cancelDeliveryPlan(sub,5);
  assert.equal(cancelled.endsDay,30);
  assert.equal(useDeliveryPlan(cancelled,'o1',6,true,{storeId:'store-1',subtotal:500}).orders.length,1);
  assert.throws(()=>renewDeliveryPlan(cancelled,30,true));
  assert.throws(()=>renewDeliveryPlan(sub,30,false));
  assert.equal(renewDeliveryPlan(sub,30,true).endsDay,60);
});
