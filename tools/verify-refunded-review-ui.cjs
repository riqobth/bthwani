// UI contract test. The real delivered/full-refund transaction is covered by
// refunded_delivery_review_verify.sql in the isolated market verifier.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {context,page,origin}=await login(browser,'customer');
  const response=await context.request.get(origin+'/orders');assert.ok(response.ok());
  const orders=await response.json(),sample=orders.find(o=>o.handoverMethod==='delivery');
  assert.ok(sample,'A synthetic delivery order is required');
  const order={...sample,status:'completed',deliveryStatus:'delivered',paymentStatus:'settled'};
  for(const key of ['itemRemovalPending','acceptanceReady','afterDeliveryReview','returnedItems','assignedVehicle','paymentSplit'])delete order[key];
  await page.route(url=>url.pathname==='/orders/'+order.id,route=>route.fulfill({json:order}));
  let score=null;
  await page.route(url=>url.pathname==='/me/order-store-ratings/'+order.id,route=>{
   if(route.request().method()==='PUT')score=route.request().postDataJSON().score;
   return route.fulfill({json:{orderId:order.id,storeId:order.storeId,score,revision:score===null?null:'1'}});
  });
  await page.route(url=>url.pathname==='/me/store-reviews/'+order.id,route=>route.fulfill({
   json:{orderId:order.id,state:'none',body:null,revision:null}
  }));
  await page.goto(origin+'/?order='+order.id);
  const panel=page.getByTestId('order-store-rating');
  await panel.getByRole('button',{name:'4 من 5',exact:true}).click({timeout:60000});
  await panel.getByRole('button',{name:'مراجعة التقييم'}).click();
  await panel.getByRole('button',{name:'تأكيد التقييم'}).click();
  await panel.getByLabel('نص المراجعة').waitFor({timeout:30000});
  assert.equal(score,4);await audit(page,panel);
  console.log('PASS completed delivery review UI contract, rating confirmation, RTL and axe (mocked read/write)');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
