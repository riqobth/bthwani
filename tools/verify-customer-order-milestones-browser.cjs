// Read-only check against a local synthetic customer with an active Store Order.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {context,origin,page}=await login(browser,'customer');
  const response=await context.request.get(origin+'/orders');
  assert.equal(response.status(),200);
  const order=(await response.json()).find(o=>o.status==='ready'&&o.handoverMethod==='delivery'&&o.deliveryStatus!=='returned');
  assert.ok(order,'Synthetic ready delivery order required');
  await page.setViewportSize({width:390,height:844});
  await page.goto(origin+'/?orders=1');
  const card=page.getByTestId('customer-history-order-'+order.id);
  await card.getByRole('button',{name:'عرض تفاصيل الطلب'}).click({timeout:60000});
  await card.getByText('مسار الطلب',{exact:true}).waitFor();
  const current=order.deliveryStatus==='picked_up'?'الطلب في الطريق':'استلام الكابتن';
  await card.getByText(current,{exact:true}).waitFor();
  await audit(page,card);
  console.log('PASS Customer order milestones, custody state, Arabic RTL and scoped axe');
 }finally{await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1});
