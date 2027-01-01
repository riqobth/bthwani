import test from 'node:test';
import assert from 'node:assert/strict';
import {customerOrderGuidance} from './order-guidance.ts';

test('only platform delivery promises a platform captain search',()=>{
 const order={status:'ready',handoverMethod:'delivery',paymentStatus:'held'};
 assert.equal(customerOrderGuidance({...order,deliverySource:'bthwani',deliveryStatus:'offered'}),'تبحث المنصة عن كابتن يقبل المهمة.');
 assert.equal(customerOrderGuidance({...order,deliverySource:'store'}),undefined);
 assert.equal(customerOrderGuidance({...order,deliverySource:'store',deliveryStatus:'expired'}),undefined);
 assert.equal(customerOrderGuidance({...order,deliverySource:'bthwani',deliveryStatus:'picked_up'}),'الطلب في الطريق إليك.');
});
