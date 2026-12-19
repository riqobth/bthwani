const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {orderPageByPriority}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/merchant/src/features/orders/order-priority.js'));
test('prioritizes actionable orders without changing the server page',()=>{
 const rows=[
  {id:9,status:'completed'},{id:8,status:'accepted'},
  {id:7,status:'ready',deliveryStatus:'assigned'},{id:6,status:'pending'},
  {id:5,status:'pending'},{id:4,status:'completed',afterDeliveryReview:{acknowledgedAt:null}},
 ];
 assert.deepEqual(orderPageByPriority(rows).map(x=>x.id),[6,5,7,4,8,9]);
 assert.deepEqual(rows.map(x=>x.id),[9,8,7,6,5,4]);
});
