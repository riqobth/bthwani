const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const modulePath=name=>path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/validation/'+name+'.js');
const {parseOrderTenderSplit,customerOrder,parseReviewedCheckout,reviewedOrder}=require(modulePath('commerce'));
const {parseCheckoutPaymentReadiness}=require(modulePath('payment-readiness'));
const split={walletMinor:300,cashMinor:200,currency:'YER',state:'unpaid'};
const order={id:1,storeId:2,status:'pending',currency:'YER',totalMinor:500,revision:'1',
 handoverMethod:'delivery',deliverySource:'bthwani',paymentStatus:'unpaid',paymentSplit:split,
 deliveryDestination:{serviceAreaId:3,cityName:'مدينة',serviceAreaName:'منطقة',address:'شارع',recipientName:'منى'},
 items:[{itemId:4,title:'خبز',unit:'piece',unitPriceMinor:500,quantity:1,lineTotalMinor:500}]};
const checkout={requestId:'11111111-1111-4111-8111-111111111111',storeId:2,
 handoverMethod:'delivery',deliverySource:'bthwani',
 deliveryDestination:{serviceAreaId:3,address:'شارع',recipientName:'منى'},paymentMode:'mixed',walletMinor:300,riskConfirmed:true,
 items:[{itemId:4,quantity:1,expected:{title:'خبز',unit:'piece',priceMinor:500,currency:'YER'}}]};
const rejects=f=>assert.throws(f,e=>e.status===503);
test('mixed checkout binds exact reviewed shares and delivery',()=>{
 assert.equal(parseReviewedCheckout(checkout).walletMinor,300);
 assert.equal(reviewedOrder(order,checkout).paymentSplit.cashMinor,200);
 for(const bad of [{...checkout,walletMinor:0},{...checkout,walletMinor:500},{...checkout,walletMinor:1.5},
  {...checkout,walletMinor:undefined},{...checkout,paymentMode:'cash'},{...checkout,deliverySource:'store'},
  {...checkout,extra:true}])rejects(()=>parseReviewedCheckout(bad));
 rejects(()=>reviewedOrder(order,{...checkout,walletMinor:301}));
 rejects(()=>reviewedOrder(order,{...checkout,paymentMode:'wallet'}));
});
test('mixed projections bind state, totals, currency and platform delivery',()=>{
 for(const [state,paymentStatus,status] of [
  ['unpaid','unpaid','pending'],['wallet_held','held','ready'],['cash_collected','cash_collected','completed'],
  ['settled','settled','completed'],['released','released','cancelled']
 ]){
  const row={...order,status,paymentStatus,paymentSplit:{...split,state}};
  assert.equal(customerOrder(row).paymentSplit.state,state);
  rejects(()=>customerOrder({...row,paymentStatus:paymentStatus==='held'?'unpaid':'held'}));
 }
 for(const value of [{...split,cashMinor:199},{...split,walletMinor:0},{...split,currency:'USD'},
  {...split,state:'unknown'},{...split,extra:true}])rejects(()=>parseOrderTenderSplit(value,500,'YER'));
 rejects(()=>customerOrder({...order,deliverySource:'store'}));
 assert.equal(parseCheckoutPaymentReadiness({storeId:2,currency:'YER',state:'mixed'},2,'YER').state,'mixed');
});
