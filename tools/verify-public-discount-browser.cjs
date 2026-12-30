// Run against the local synthetic market with the Merchant Customer wallet funded.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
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
  runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const customer=await login(browser,'customer','customer');
  const merchant=await login(browser,'merchant','merchant');
  const stores=await merchant.context.request.get(merchant.origin+'/stores');
  assert.equal(stores.status(),200);
  const merchantScope=stores.headers()['x-merchant-context'];
  assert.ok(merchantScope);
  const page=await customer.context.newPage();
  const quote=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/public/stores/1/discount-quote',{timeout:60000});
  await page.goto(customer.origin+'/store/1');
  await page.getByRole('button',{name:/^إضافة خبز بر · رغيف$/}).click({timeout:60000});
  const first=await quote;
  assert.ok(first.ok(),'Public quote failed');
  const initial=await first.json();
  assert.ok(initial.discount&&initial.discount.discountMinor>0,'Synthetic public discount missing');
  await page.getByText(/خصم خصم تجريبي/).waitFor({timeout:60000});
  await page.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  await audit(page);
  const submitted=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders',{timeout:60000});
  await page.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  const response=await submitted;
  assert.ok(response.ok(),'Checkout failed '+response.status());
  const body=response.request().postDataJSON(),order=await response.json();
  assert.equal(body.automaticDiscountReview.campaignId,initial.discount.campaignId);
  assert.equal(body.expectedTotalMinor,initial.finalSubtotalMinor);
  assert.equal(order.appliedCoupon.discountMinor,initial.discount.discountMinor);
  const merchantOrder=await merchant.context.request.get(merchant.origin+'/stores/1/orders/'+order.id,{headers:{'X-Merchant-Context':merchantScope}});
  assert.equal(merchantOrder.status(),200);
  assert.equal((await merchantOrder.json()).totalMinor,order.totalMinor);
  const headers=await response.request().allHeaders();
  for(const key of ['cookie','host','content-length','connection'])delete headers[key];
  const replay=await customer.context.request.post(customer.origin+'/orders',{headers,data:body});
  assert.equal(replay.status(),200);
  assert.equal((await replay.json()).id,order.id);
  await page.goto(customer.origin+'/store/1');
  await page.getByRole('button',{name:'المنتجات بالقياس المتغير'}).click({timeout:60000});
  await page.getByRole('button',{name:/تمر تجريبي بالوزن/}).click({timeout:60000});
  const measured=page.getByLabel(/المقدار المطلوب/);
  await measured.waitFor({timeout:60000});
  await measured.fill('2');
  await page.getByText(/خصم خصم تجريبي/).waitFor({timeout:60000});
  await audit(page);
  const measuredResponse=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders',{timeout:60000});
  await page.getByRole('button',{name:/^تأكيد طلب القياس/}).click();
  const measuredResult=await measuredResponse;
  assert.ok(measuredResult.ok(),'Measured checkout failed '+measuredResult.status());
  const measuredBody=measuredResult.request().postDataJSON(),measuredOrder=await measuredResult.json();
  assert.ok(measuredBody.automaticDiscountReview.discountMinor>0);
  assert.equal(measuredOrder.appliedCoupon.discountMinor,measuredBody.automaticDiscountReview.discountMinor);
  assert.equal(measuredOrder.totalMinor,measuredBody.expectedTotalMinor);
  const measuredMerchant=await merchant.context.request.get(merchant.origin+'/stores/1/orders/'+measuredOrder.id,{headers:{'X-Merchant-Context':merchantScope}});
  assert.equal(measuredMerchant.status(),200);
  assert.equal((await measuredMerchant.json()).totalMinor,measuredOrder.totalMinor);
  console.log('PASS automatic public discount, reviewed checkout, replay, RTL and axe; order '+order.id);
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
