const {test}=require('node:test');
const assert=require('node:assert/strict');
const {join}=require('node:path');
const {orderReceiptText}=require(join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/customer/src/features/orders/order-receipt-text.js'));

test('shared summaries distinguish wallet holds, collection, release and settlement in Arabic',()=>{
 const order={id:10,storeId:7,status:'pending',currency:'YER',totalMinor:500,items:[]};
 for(const [state,label] of Object.entries({
  unpaid:'بانتظار حجز حصة المحفظة',wallet_held:'حصة المحفظة محجوزة والنقد مستحق عند التسليم',
  cash_collected:'سُجل تحصيل النقد',settled:'تمت تسوية الحصتين',released:'أُعيدت حصة المحفظة',
 })){
  const text=orderReceiptText({...order,paymentSplit:{walletMinor:300,cashMinor:200,state}});
  assert.ok(text.includes('حصة المحفظة: 3.00 YER'));
  assert.ok(text.includes('حصة النقد: 2.00 YER'));
  assert.ok(text.endsWith('حالة التقسيم: '+label));
 }
 assert.ok(orderReceiptText({...order,paymentStatus:'held'}).endsWith('حالة الدفع: المبلغ محجوز في المحفظة'));
});
