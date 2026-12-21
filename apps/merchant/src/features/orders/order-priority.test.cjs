const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {orderPageByPriority,merchantOrderGuidance}=process.env.BTHWANI_CLIENT_TEST_OUTPUT
 ?require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/orders/order-priority.js'))
 :require('./order-priority.ts');
test('prioritizes actionable orders without changing the server page',()=>{
 const rows=[
  {id:9,status:'completed'},{id:8,status:'accepted'},
  {id:7,status:'ready',deliveryStatus:'assigned'},{id:6,status:'pending'},
  {id:5,status:'pending'},{id:4,status:'completed',afterDeliveryReview:{acknowledgedAt:null}},
 ];
 assert.deepEqual(orderPageByPriority(rows).map(x=>x.id),[6,5,7,4,8,9]);
 assert.deepEqual(rows.map(x=>x.id),[9,8,7,6,5,4]);
});

test('guidance follows the current order state and does not claim completion',()=>{
 assert.match(merchantOrderGuidance({status:'pending'}),/القبول/);
 assert.match(merchantOrderGuidance({status:'accepted'}),/جهّز/);
 assert.match(merchantOrderGuidance({status:'ready',deliveryStatus:'assigned'}),/تحقق/);
 assert.match(merchantOrderGuidance({status:'ready',deliveryStatus:'expired'}),/انتهى/);
 assert.match(merchantOrderGuidance({status:'ready',handoverMethod:'delivery'}),/العميل/);
 assert.equal(merchantOrderGuidance({status:'completed'}),undefined);
 assert.equal(merchantOrderGuidance({status:'ready',deliveryStatus:'delivered'}),undefined);
 assert.match(merchantOrderGuidance({status:'completed',afterDeliveryReview:{acknowledgedAt:null}}),/بلاغ/);
});

test('delivery guidance distinguishes custody and unavailable next steps',()=>{
 for(const [stage,word] of [['authorized','استلام'],['picked_up','الكابتن'],['offered','قبول']])
  assert.ok(merchantOrderGuidance({status:'ready',deliveryStatus:stage}).includes(word));
 assert.ok(merchantOrderGuidance({status:'ready',handoverMethod:'pickup'}).includes('عميل'));
 assert.ok(merchantOrderGuidance({status:'ready',afterDeliveryReview:{acknowledgedAt:'2026-01-01'}})===undefined);
});
