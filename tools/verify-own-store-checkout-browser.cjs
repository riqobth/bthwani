// Run against the local synthetic market with the Merchant Customer wallet funded.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
const recoveryMode=process.env.CHECKOUT_RECOVERY;
const draftCheckout=process.argv.includes('--draft');
const basketReview=process.argv.includes('--basket-review');
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
async function login(browser,role,host){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+host+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const result=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(result.ok()||result.status()===303);
 return {context,origin};
}
async function audit(page){
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await page.addScriptTag({path:axe});
 assert.deepEqual(await page.evaluate(async()=>(await window.axe.run(document,{
  runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>({id:v.id,targets:v.nodes.map(n=>n.target)}))),[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const merchant=await login(browser,'merchant','merchant');
  const owner=await login(browser,'merchant','customer');
  const outsider=await login(browser,'customer','customer');
  const merchantProfile=await merchant.context.request.get(merchant.origin+'/me');
  const customerProfile=await owner.context.request.get(owner.origin+'/me');
  assert.equal(merchantProfile.status(),200);
  assert.equal(customerProfile.status(),200);
  const merchantPerson=(await merchantProfile.json()).personId;
  assert.ok(Number.isSafeInteger(merchantPerson));
  assert.equal((await customerProfile.json()).personId,merchantPerson);
  const stores=await merchant.context.request.get(merchant.origin+'/stores');
  assert.equal(stores.status(),200);
  const scope=stores.headers()['x-merchant-context'];
  assert.ok(scope);
  const bakery=(await stores.json()).find(s=>s.name==='مخبز التجربة');
  assert.ok(bakery,'Synthetic owned Store missing');
  const page=await owner.context.newPage();
  if(recoveryMode)await page.setViewportSize({width:390,height:844});
  let sibling;
  if(basketReview){
   const published=await (await owner.context.request.get(owner.origin+'/public/stores')).json();
   sibling=published.find(store=>store.id!==bakery.id&&store.pickupEnabled);
   assert.ok(sibling,'Second synthetic Store missing');
   await page.goto(owner.origin+'/store/'+sibling.id);
   await page.getByRole('button',{name:/^إضافة (حليب|لبن تجريبي) · عبوة$/}).first().click({timeout:60000});
  }
  if(draftCheckout){
   const offers=await (await owner.context.request.get(owner.origin+'/public/stores/'+bakery.id+'/items')).json();
   const item=offers.find(offer=>offer.centralPickup||offer.pickupBranchIds.length);
   assert.ok(item,'Synthetic orderable Offer missing');
   const response=await merchant.context.request.post(merchant.origin+'/stores/'+bakery.id+'/draft-orders',{
    headers:{'X-Merchant-Context':scope,Origin:merchant.origin,Referer:merchant.origin+'/'},
    data:{items:[{itemId:item.id,quantity:1}]},
   });
   assert.ok(response.ok(),'Draft creation failed: '+response.status());
   const draft=await response.json();
   assert.equal(draft.reservesStockOrFunds,false);
   await page.goto(owner.origin+'/draft-orders/'+draft.reviewToken);
   await page.getByRole('button',{name:'تسجيل الدخول لتأكيد الطلب',exact:true}).click({timeout:30000});
  }else{
   await page.goto(owner.origin+'/store/'+bakery.id);
   await page.getByRole('button',{name:/^إضافة (خبز بر · رغيف|عسل تجريبي · عبوة)$/}).first().click({timeout:60000});
   if(basketReview){
    await page.goto(owner.origin+'/?cart=1');
    await page.getByRole('button',{name:'مراجعة سلال المتاجر',exact:true}).click({timeout:30000});
    await page.getByTestId('basket-review-'+bakery.id).getByRole('button',{name:'فتح سلة المتجر'}).click({timeout:30000});
   }
   const invoice=page.getByRole('button',{name:/عرض الفاتورة/});
   const summary=page.getByTestId('checkout-price-summary');
   await summary.or(invoice).first().waitFor();
   if(!await summary.isVisible())await invoice.click();
  }
  await page.getByTestId('checkout-price-summary').waitFor({timeout:60000});
  await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  await page.getByTestId('checkout-price-summary').getByText('الأصناف قبل الخصم',{exact:true}).waitFor();
  await audit(page);
  let browserPosts=0,receiptReads=0,sent;
  const checkoutURL=url=>new URL(url).pathname==='/orders';
  if(recoveryMode){
   await page.route('**/orders/requests/*',async route=>{
    assert.equal(route.request().method(),'GET');
    assert.equal(new URL(route.request().url()).pathname,'/orders/requests/'+sent.body.requestId);
    receiptReads++;
    if(receiptReads===1)return route.fulfill({status:404,json:{}});
    if(receiptReads===2||recoveryMode==='manual'&&receiptReads===3)return route.fulfill({status:503,json:{}});
    await route.continue();
   });
   await page.route(checkoutURL,async route=>{
    if(route.request().method()!=='POST')return route.continue();
    browserPosts++;
    const request=route.request();
    const response=await route.fetch({maxRetries:0});
    sent={response,body:request.postDataJSON(),headers:await request.allHeaders()};
    await route.abort('connectionreset');
   });
  }
  const submitted=recoveryMode?undefined:
   page.waitForResponse(r=>r.request().method()==='POST'&&checkoutURL(r.url()),{timeout:60000});
  await page.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  if(recoveryMode==='manual'){
   await page.getByText('لم تظهر نتيجة الطلب بعد. يمكنك التحقق مجددًا من المحاولة المحفوظة.',{exact:true}).waitFor({timeout:30000});
   assert.equal(receiptReads,3);
   assert.equal(browserPosts,1);
   if(!draftCheckout)await page.reload();
   const check=page.getByRole('button',{name:'التحقق من نتيجة الطلب',exact:true});
   await check.waitFor({timeout:30000});
   if(!draftCheckout){
    const expected=sent.body.expectedTotalMinor;
    const goods=sent.body.items.reduce((sum,item)=>sum+item.quantity*item.expected.priceMinor,0);
    if(process.env.CHECKOUT_EXPECT_DISCOUNT)assert.ok(expected<goods);
    await page.getByText(`إجمالي الطلب عند المراجعة ${(expected/100).toFixed(2)} YER`,{exact:true}).waitFor();
   }
   await audit(page);
   await check.click();
  }
  if(recoveryMode){
   const recorded=basketReview?page.getByText(/تم تسجيل الطلب رقم/).first():page.getByTestId('customer-order-receipt');
   await recorded.waitFor({timeout:30000});
   assert.equal(browserPosts,1);
   assert.equal(receiptReads,recoveryMode==='manual'?4:3);
  }
  const response=sent?.response??await submitted;
  assert.ok(response.ok(),'Checkout failed: '+response.status());
  const order=await response.json();
  assert.ok(Number.isSafeInteger(order.id)&&order.id>0);
  assert.equal(order.paymentStatus,'unpaid');
  const request=sent?undefined:response.request();
  const headers=sent?.headers??await request.allHeaders();
  for(const key of ['cookie','host','content-length','connection'])delete headers[key];
  if(recoveryMode){
   assert.ok((await owner.context.request.get(owner.origin+'/orders/requests/'+sent.body.requestId,{headers})).ok());
  }
  const replay=await owner.context.request.post(owner.origin+'/orders',{headers,data:sent?.body??request.postDataJSON()});
  assert.equal(replay.status(),200,'Checkout replay failed');
  assert.equal((await replay.json()).id,order.id);
  if(basketReview){
   const result=page.getByTestId('basket-review-order-'+order.id);
   await result.waitFor({timeout:30000});
   assert.ok(await page.getByTestId('basket-review-'+sibling.id).isVisible());
   assert.equal(await page.getByTestId('customer-order-receipt').count(),0);
   await result.getByRole('button',{name:'عرض إيصال الطلب'}).click();
  }
  const orderCard=page.getByTestId('customer-order-receipt');
  await orderCard.waitFor({timeout:60000});
  await orderCard.getByRole('button',{name:'الدفع بالمحفظة',exact:true}).click({timeout:60000});
  const payment=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders/'+order.id+'/pay',{timeout:60000});
  await orderCard.getByRole('button',{name:/^تأكيد حجز /}).click();
  assert.ok((await payment).ok(),'Wallet payment failed');
  const receipt=await owner.context.request.get(owner.origin+'/orders/'+order.id);
  assert.equal(receipt.status(),200);
  assert.equal((await receipt.json()).paymentStatus,'held');
  await page.goto(owner.origin+'/?orders=1');
  await page.getByTestId('customer-history-order-'+order.id).waitFor({timeout:30000});
  const merchantReceipt=await merchant.context.request.get(merchant.origin+'/stores/'+bakery.id+'/orders/'+order.id,{
   headers:{'X-Merchant-Context':scope}});
  assert.equal(merchantReceipt.status(),200);
  assert.equal((await merchantReceipt.json()).id,order.id);
  const denied=await outsider.context.request.get(outsider.origin+'/orders/'+order.id);
  assert.ok([403,404].includes(denied.status()),'Unrelated Customer could read the order');
  console.log('PASS owner Customer '+(draftCheckout?'draft ':'')+'checkout, payment, replay, Merchant readback, isolation, RTL and axe; order '+order.id+(recoveryMode?' with '+recoveryMode+' recovery':''));
 }finally{await browser.close();}
})().catch(e=>{console.error(e.message);process.exitCode=1});
