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
  await page.goto(owner.origin+'/store/'+bakery.id);
  await page.getByRole('button',{name:/^إضافة (خبز بر · رغيف|عسل تجريبي · عبوة)$/}).first().click({timeout:60000});
  await page.getByTestId('checkout-price-summary').waitFor({timeout:60000});
  await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  await page.getByTestId('checkout-price-summary').getByText('الأصناف قبل الخصم',{exact:true}).waitFor();
  await audit(page);
  const submitted=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders',{timeout:60000});
  await page.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  const response=await submitted;
  assert.ok(response.ok(),'Checkout failed: '+response.status());
  const order=await response.json();
  assert.ok(Number.isSafeInteger(order.id)&&order.id>0);
  assert.equal(order.paymentStatus,'unpaid');
  const request=response.request();
  const headers=await request.allHeaders();
  for(const key of ['cookie','host','content-length','connection'])delete headers[key];
  const replay=await owner.context.request.post(owner.origin+'/orders',{headers,data:request.postDataJSON()});
  assert.equal(replay.status(),200,'Checkout replay failed');
  assert.equal((await replay.json()).id,order.id);
  await page.goto(owner.origin+'/?orders=1');
  const orderCard=page.getByTestId('customer-history-order-'+order.id);
  await orderCard.waitFor({timeout:60000});
  await orderCard.getByRole('button',{name:'الدفع بالمحفظة',exact:true}).click({timeout:60000});
  const payment=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders/'+order.id+'/pay',{timeout:60000});
  await orderCard.getByRole('button',{name:/^تأكيد حجز /}).click();
  assert.ok((await payment).ok(),'Wallet payment failed');
  const receipt=await owner.context.request.get(owner.origin+'/orders/'+order.id);
  assert.equal(receipt.status(),200);
  assert.equal((await receipt.json()).paymentStatus,'held');
  const merchantReceipt=await merchant.context.request.get(merchant.origin+'/stores/'+bakery.id+'/orders/'+order.id,{
   headers:{'X-Merchant-Context':scope}});
  assert.equal(merchantReceipt.status(),200);
  assert.equal((await merchantReceipt.json()).id,order.id);
  const denied=await outsider.context.request.get(outsider.origin+'/orders/'+order.id);
  assert.ok([403,404].includes(denied.status()),'Unrelated Customer could read the order');
  console.log('PASS owner Customer checkout, payment, replay, Merchant readback, isolation, RTL and axe; order '+order.id);
 }finally{await browser.close();}
})().catch(e=>{console.error(e.message);process.exitCode=1});
