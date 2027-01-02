// Verify the Customer-to-Merchant private coupon journey against the local market.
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
  const customer=await login(browser,'customer','customer'),merchant=await login(browser,'merchant','merchant');
  const other=await login(browser,'captain','customer');
  const operator=await login(browser,'operator','operator');
  const page=customer.page;
  await page.goto(customer.origin+'/store/1');
  await page.getByRole('button',{name:'رمز قسيمة مخصصة',exact:true}).click({timeout:60000});
  const issued=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/me/stores/1/coupon-recipient',{timeout:60000});
  void issued.catch(()=>{});
  await page.getByRole('button',{name:'إصدار رمز للمتجر',exact:true}).click();
  const response=await issued;assert.equal(response.status(),201);
  const recipient=(await response.json()).code;assert.match(recipient,/^[a-f0-9]{64}$/);
  await page.getByText(recipient,{exact:true}).waitFor();await audit(page);
  const stores=await merchant.context.request.get(merchant.origin+'/stores');
  const headers={'X-Merchant-Context':stores.headers()['x-merchant-context'],Origin:merchant.origin};
  const mp=merchant.page,code='PRIVATE'+Date.now().toString(36).toUpperCase();
  await mp.goto(merchant.origin+'/?section=promotions');
  await mp.getByLabel('رمز الكوبون').fill(code,{timeout:60000});
  await mp.getByLabel('رمز المستفيد من العميل (اختياري)').fill(recipient);
  await mp.getByLabel('عنوان العرض').fill('قسيمة مخصصة تجريبية');
  await mp.getByLabel('نسبة الخصم (%)').fill('100');await audit(mp);
  const created=mp.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/stores/1/coupons');
  await mp.getByRole('button',{name:'إنشاء الكوبون',exact:true}).click();
  const cr=await created;assert.equal(cr.status(),201);
  const coupon=await cr.json();assert.equal(coupon.customerBound,true);
  if(process.env.BTHWANI_BOUND_COUPON_FILE)
   fs.writeFileSync(process.env.BTHWANI_BOUND_COUPON_FILE,code,{mode:0o600});
  await operator.page.goto(operator.origin+'/#/promotions');
  await operator.page.getByRole('row').filter({hasText:code}).getByText('مخصص لعميل واحد').waitFor({timeout:60000});
  await audit(operator.page);
  const input=cr.request().postDataJSON();
  const replay=await merchant.context.request.post(merchant.origin+'/stores/1/coupons',{headers,data:input});
  assert.equal(replay.status(),201);assert.equal((await replay.json()).id,coupon.id);
  const validation={code,subtotalMinor:100,currency:'YER'};
  for(const [actor,endpoint,valid] of [[customer,'/me',true],[other,'/me',false],[customer,'/public',false]]){
   const result=await actor.context.request.post(actor.origin+endpoint+'/stores/1/coupons/validate',{
    headers:{Origin:actor.origin},data:validation});
   assert.equal(result.status(),200);assert.equal((await result.json()).valid,valid);
  }
  const now=Date.now();
  const campaign=await merchant.context.request.post(merchant.origin+'/stores/1/marketing/campaigns',{headers,data:{
   couponId:coupon.id,title:'حملة ممنوعة',startsAt:new Date(now-60000).toISOString(),
   endsAt:new Date(now+86400000).toISOString(),platformOptIn:false}});
  assert.equal(campaign.status(),409);
  await page.getByRole('button',{name:'إغلاق رمز القسيمة',exact:true}).click();
  await page.getByRole('button',{name:/^إضافة خبز بر · رغيف$/}).click({timeout:60000});
  // Enter the private code through the checkout coupon control.
  await page.getByRole('button',{name:'لديك رمز كوبون؟',exact:true}).click();
  const couponField=page.getByLabel(/رمز (الكوبون|القسيمة)/).first();
  await couponField.fill(code,{timeout:60000});
  await page.getByRole('button',{name:'تحقق من الكوبون'}).click();
  await page.getByText(/كوبون صالح:/).waitFor();
  await page.getByText('هذه القسيمة مخصصة لحسابك.').waitFor();
  const orderResponse=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders',{timeout:60000});
  await page.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  const order=await orderResponse;assert.ok(order.ok(),'Checkout '+order.status());
  const receipt=await order.json();assert.equal(receipt.appliedCoupon.code,code);assert.equal(receipt.totalMinor,0);
  const read=await merchant.context.request.get(merchant.origin+'/stores/1/orders/'+receipt.id,{headers});
  assert.equal(read.status(),200);
  console.log('PASS bound coupon issuance, merchant creation and replay, authorization, campaign rejection, checkout, RTL and axe; order '+receipt.id);
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
