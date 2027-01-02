// Creates and pays one disposable order in the local synthetic market.
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const insufficient=process.argv.includes('--insufficient');
  const {origin,context,page}=await login(browser,'customer',insufficient?'merchant':'customer');
  if(insufficient){
   const wallets=await(await context.request.get(origin+'/wallet')).json();
   assert.ok(!wallets.some(w=>w.currency==='YER'&&w.balanceMinor>0),'Use an unfunded synthetic Merchant Customer');
  }
  await page.goto(origin+'/store/1');
  await page.getByRole('button',{name:/^إضافة (خبز بر · رغيف|عسل تجريبي · عبوة)$/}).first().click({timeout:60000});
  const invoice=page.getByRole('button',{name:/عرض الفاتورة/});
  const summary=page.getByTestId('checkout-price-summary');
  await summary.or(invoice).first().waitFor();
  if(!await summary.isVisible())await invoice.click();
  await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  const submitted=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders');
  await page.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  const response=await submitted;
  assert.ok(response.ok(),'Checkout '+response.status());
  const order=await response.json();
  const receipt=process.argv.includes('--receipt');
  await page.goto(origin+(receipt?'/?order='+order.id:'/?orders=1'));
  const card=page.getByTestId(receipt?'customer-order-receipt':'customer-history-order-'+order.id);
  await card.getByRole('button',{name:'الدفع بالمحفظة'}).click();
  const confirm=card.getByRole('button',{name:/تأكيد حجز/});
  await confirm.waitFor();
  if(receipt)await audit(page,card);
  if(insufficient){
   await card.getByText('الرصيد غير كافٍ',{exact:false}).waitFor();
   assert.equal(await confirm.isDisabled(),true);
   const requestId=randomUUID();
   const rejected=await context.request.post(origin+'/orders/'+order.id+'/pay',{
    headers:{Origin:origin,Referer:origin+'/'},
    data:{requestId,terms:{revision:order.revision,totalMinor:order.totalMinor,currency:order.currency}},
   });
   assert.equal(rejected.status(),409);
   assert.equal((await rejected.json()).code,'insufficient_wallet_balance');
   const read=await context.request.get(origin+'/orders/'+order.id+'/payment-attempts/'+requestId);
   assert.equal(read.status(),200);
   assert.equal((await read.json()).state,'absent');
   // Simulate a stale balance so the authoritative server rejects the write.
   await page.route('**/wallet',route=>route.fulfill({status:200,json:[
    {accountId:1,currency:order.currency,balanceMinor:order.totalMinor},
   ]}));
   await card.getByRole('button',{name:'تراجع'}).click();
   await card.getByRole('button',{name:'الدفع بالمحفظة'}).click();
   await confirm.waitFor();
   const failedPayment=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders/'+order.id+'/pay');
   await confirm.click();
   assert.equal((await failedPayment).status(),409);
   await page.getByText('الرصيد غير كافٍ لحجز المبلغ. اشحن المحفظة ثم أعد الدفع.').waitFor();
   console.log('PASS insufficient balance, stale balance rejection, specific guidance and no payment attempt');
   return;
  }
  assert.ok(await confirm.isEnabled(),'Fund the local synthetic customer wallet before this test');
  const lostResponse=process.argv.includes('--lost-response');
  let committedReceipt,writeCount=0;
  if(lostResponse)await page.route('**/orders/'+order.id+'/pay',async route=>{
   writeCount++;
   const response=await route.fetch();
   assert.equal(response.status(),200);
   committedReceipt=await response.json();
   await route.fulfill({status:503,json:{code:'unavailable'}});
  });
  const payment=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders/'+order.id+'/pay');
  await confirm.click();
  const paid=await payment;
  assert.equal(paid.status(),lostResponse?503:200);
  if(receipt)await card.getByText('المبلغ محجوز في المحفظة',{exact:true}).waitFor();
  const request=paid.request(),headers=await request.allHeaders();
  for(const key of ['cookie','host','content-length','connection'])delete headers[key];
  const replay=await context.request.post(origin+'/orders/'+order.id+'/pay',{headers,data:request.postDataJSON()});
  assert.equal(replay.status(),200);
  assert.equal((await replay.json()).entryId,(lostResponse?committedReceipt:await paid.json()).entryId);
  const original=request.postDataJSON();
  const conflict=await context.request.post(origin+'/orders/'+order.id+'/pay',{headers,
   data:{...original,terms:{...original.terms,totalMinor:original.terms.totalMinor+1}}});
  assert.equal(conflict.status(),409,'Reusing the request with different terms must fail');
  const read=await context.request.get(origin+'/orders/'+order.id+'/payment-attempts/'+request.postDataJSON().requestId);
  assert.equal(read.status(),200);
  assert.equal((await read.json()).state,'held');
  if(lostResponse){
   await page.waitForFunction(()=>!Object.keys(sessionStorage).some(key=>key.startsWith('bthwani.customer.order-actions.v1.')));
   assert.equal(writeCount,1,'Recovery must not submit another payment');
  }
  console.log('PASS synthetic payment, exact replay, conflicting terms and durable held readback'+
   (lostResponse?', recovered interrupted response':''));
 }finally{await browser.close()}
})().catch(error=>{console.error(error.message);process.exitCode=1});
