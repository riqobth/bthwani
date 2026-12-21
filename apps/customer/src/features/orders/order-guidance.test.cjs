const {test}=require('node:test');
const assert=require('node:assert/strict');
const {join}=require('node:path');
const {customerOrderGuidance:guide}=require(join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/customer/src/features/orders/order-guidance.js'));
test('customer guidance uses the recorded stage and leaves unknown and terminal outcomes alone',()=>{
 assert.match(guide({status:'pending'}),/قبول/);
 assert.match(guide({status:'accepted'}),/يجهز/);
 assert.match(guide({status:'ready',handoverMethod:'pickup'}),/استلام/);
 assert.match(guide({status:'ready',handoverMethod:'delivery',paymentStatus:'held'}),/طلب التوصيل/);
 assert.match(guide({status:'ready',deliveryStatus:'expired'}),/انتهى/);
 assert.match(guide({status:'ready',deliveryStatus:'picked_up'}),/الطريق/);
 assert.equal(guide({status:'ready',handoverMethod:'delivery',paymentStatus:'unpaid'}),undefined);
 assert.equal(guide({status:'cancelled',deliveryStatus:'picked_up'}),undefined);
});
