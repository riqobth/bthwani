// Run against a freshly initialized local synthetic market. The Captain must
// have no previous Store purchase or first-order reservation. Its identity is used
// as a fresh Customer, with a full discount so no wallet funding is required.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe)throw Error('Provide synthetic state and axe path');
async function login(browser,identity,host){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+host+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(path.join(state,identity+'.txt'),'utf8').trim().split('\n');
 const flow=await(await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const result=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(result.ok()||result.status()===303);
 return {context,origin,page:await context.newPage()};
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
  const merchant=await login(browser,'merchant','merchant'),customer=await login(browser,'captain','customer');
  const stores=await merchant.context.request.get(merchant.origin+'/stores');
  const scope=stores.headers()['x-merchant-context'];assert.ok(scope);
  const code='FIRST'+Date.now().toString(36).toUpperCase();
  const page=merchant.page;
  await page.goto(merchant.origin+'/?section=promotions');
  await page.getByLabel('رمز الكوبون').fill(code,{timeout:60000});
  await page.getByLabel('عنوان العرض').fill('خصم أول طلب تجريبي');
  await page.getByLabel('نسبة الخصم (%)').fill('100');
  await page.getByRole('button',{name:/أول طلب من المتجر فقط/}).click();
  await audit(page);
  const created=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/stores/1/coupons');
  await page.getByRole('button',{name:'إنشاء الكوبون',exact:true}).click();
  const response=await created;assert.equal(response.status(),201);
  const coupon=await response.json();assert.equal(coupon.firstOrderOnly,true);
  const validation={code,subtotalMinor:100,currency:'YER'};
  const privateCheck=await customer.context.request.post(customer.origin+'/me/stores/1/coupons/validate',{
   headers:{Origin:customer.origin},data:validation});
  assert.equal(privateCheck.status(),200);
  const privateResult=await privateCheck.json();
  assert.equal(privateResult.valid,true);assert.equal(privateResult.firstOrderOnly,true);
  const anonymousCheck=await customer.context.request.post(customer.origin+'/public/stores/1/coupons/validate',{
   headers:{Origin:customer.origin},data:validation});
  assert.equal(anonymousCheck.status(),200);assert.equal((await anonymousCheck.json()).reason,'not_found');
  const headers={'X-Merchant-Context':scope,Origin:merchant.origin};
  const now=Date.now();
  const campaign=await merchant.context.request.post(merchant.origin+'/stores/1/marketing/campaigns',{headers,data:{
   couponId:coupon.id,title:'عرض أول طلب تجريبي',startsAt:new Date(now-60000).toISOString(),
   endsAt:new Date(now+86400000).toISOString(),platformOptIn:false}});
  assert.equal(campaign.status(),201);
  const publicQuote=await customer.context.request.post(customer.origin+'/public/stores/1/discount-quote',{
   headers:{Origin:customer.origin},data:{subtotalMinor:100,currency:'YER'}});
  assert.equal(publicQuote.status(),200);
  assert.notEqual((await publicQuote.json()).discount?.code,code);
  const cp=customer.page;
  await cp.goto(customer.origin+'/store/1');
  const quoted=cp.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/me/stores/1/discount-quote',{timeout:60000});
  await cp.getByRole('button',{name:/^إضافة خبز بر · رغيف$/}).click({timeout:60000});
  const qr=await quoted;assert.equal(qr.status(),200);
  const quote=await qr.json();assert.equal(quote.discount?.code,code);
  await cp.getByText(/أول طلب من المتجر/).waitFor();
  await audit(cp);
  const orderResponse=cp.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders',{timeout:60000});
  await cp.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  const order=await orderResponse;assert.ok(order.ok(),'Checkout '+order.status());
  const receipt=await order.json();assert.equal(receipt.appliedCoupon.code,code);assert.equal(receipt.totalMinor,0);
  const next=await customer.context.request.post(customer.origin+'/me/stores/1/discount-quote',{
   headers:{Origin:customer.origin},data:{subtotalMinor:100,currency:qr.request().postDataJSON().currency}});
  assert.equal(next.status(),200);assert.notEqual((await next.json()).discount?.code,code);
  const read=await merchant.context.request.get(merchant.origin+'/stores/1/orders/'+receipt.id,{headers});
  assert.equal(read.status(),200);
  console.log('PASS first-order merchant creation, authenticated quote, checkout, reservation, RTL and axe; order '+receipt.id);
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
