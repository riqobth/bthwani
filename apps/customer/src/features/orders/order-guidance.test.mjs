import test from 'node:test';
import assert from 'node:assert/strict';
import {canWithdrawPlatformDelivery,customerOrderGuidance} from './order-guidance.ts';

test('only platform delivery promises a platform captain search',()=>{
 const order={status:'ready',handoverMethod:'delivery',paymentStatus:'held'};
 assert.equal(customerOrderGuidance({...order,deliverySource:'bthwani',deliveryStatus:'offered'}),'تبحث المنصة عن كابتن يقبل المهمة.');
 assert.equal(customerOrderGuidance({...order,deliverySource:'store'}),undefined);
 assert.equal(customerOrderGuidance({...order,deliverySource:'store',deliveryStatus:'expired'}),undefined);
 assert.equal(customerOrderGuidance({...order,deliverySource:'bthwani',deliveryStatus:'picked_up'}),'الطلب في الطريق إليك.');
});

test('withdraw only an active platform delivery offer',()=>{
 const order={handoverMethod:'delivery',deliverySource:'bthwani',deliveryStatus:'offered'};
 assert.equal(canWithdrawPlatformDelivery(order),true);
 for(const patch of [{deliveryStatus:'expired'},{deliveryStatus:'assigned'},{deliverySource:'store'},{handoverMethod:'pickup'}]){
  assert.equal(canWithdrawPlatformDelivery({...order,...patch}),false);
 }
});
