import test from 'node:test';
import assert from 'node:assert/strict';
import {canWithdrawPlatformDelivery,customerOrderGuidance,customerOrderMilestones} from './order-guidance.ts';

test('only platform delivery promises a platform captain search',()=>{
 const order={status:'ready',handoverMethod:'delivery',paymentStatus:'held'};
 assert.equal(customerOrderGuidance({...order,deliverySource:'bthwani',deliveryStatus:'offered'}),'تبحث المنصة عن كابتن يقبل المهمة.');
 assert.equal(customerOrderGuidance({...order,deliverySource:'store'}),undefined);
 assert.equal(customerOrderGuidance({...order,deliverySource:'store',deliveryStatus:'expired'}),undefined);
 assert.equal(customerOrderGuidance({...order,deliverySource:'bthwani',deliveryStatus:'picked_up'}),'الطلب في الطريق إليك.');
});

test('milestones reflect custody and never imply delivery for pickup or cancelled orders',()=>{
 const order={status:'ready',handoverMethod:'delivery',deliveryStatus:'authorized'};
 assert.equal(customerOrderMilestones(order).find(s=>s.state==='current').label,'استلام الكابتن');
 assert.equal(customerOrderMilestones({...order,deliveryStatus:'picked_up'}).find(s=>s.state==='current').label,'الطلب في الطريق');
 assert.ok(customerOrderMilestones({...order,status:'completed'}).every(s=>s.state==='done'));
 assert.equal(customerOrderMilestones({...order,handoverMethod:'pickup'}).length,3);
 assert.deepEqual(customerOrderMilestones({...order,status:'cancelled'}),[]);
});

test('withdraw only an active platform delivery offer',()=>{
 const order={handoverMethod:'delivery',deliverySource:'bthwani',deliveryStatus:'offered'};
 assert.equal(canWithdrawPlatformDelivery(order),true);
 for(const patch of [{deliveryStatus:'expired'},{deliveryStatus:'assigned'},{deliverySource:'store'},{handoverMethod:'pickup'}]){
  assert.equal(canWithdrawPlatformDelivery({...order,...patch}),false);
 }
});
