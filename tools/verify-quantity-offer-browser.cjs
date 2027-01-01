// Run against the local synthetic market. The merchant also acts as a Customer
// to place an unpaid pickup order in its own synthetic store.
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
  const merchant=await login(browser,'merchant','merchant'),customer=await login(browser,'merchant','customer');
  const stores=await merchant.context.request.get(merchant.origin+'/stores');
  const scope=stores.headers()['x-merchant-context'];assert.ok(scope);
  const bakery=(await stores.json()).find(s=>s.name==='مخبز التجربة');assert.ok(bakery);
  const code='QTY'+Date.now().toString(36).toUpperCase();
  const page=merchant.page;await page.goto(merchant.origin+'/?section=promotions');
  await page.getByRole('button',{name:'اشترِ واحصل على مكافأة'}).click({timeout:60000});
  await page.getByLabel('رمز الكوبون').fill(code);
  await page.getByLabel('عنوان العرض').fill('مكافأة الكمية التجريبية');
  await page.getByLabel('نسبة خصم المكافأة (%)').fill('100');
  await page.getByLabel('بحث في أصناف المتجر').fill('عسل تجريبي');
  await page.getByText('عسل تجريبي · عبوة',{exact:true}).last().waitFor({timeout:60000});
  await page.getByRole('button',{name:'للشراء',exact:true}).first().click();
  await page.getByRole('button',{name:'للمكافأة',exact:true}).first().click();
  await audit(page);
  const created=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/stores/'+bakery.id+'/coupons');
  await page.getByRole('button',{name:'إنشاء الكوبون',exact:true}).click();
  const response=await created;assert.equal(response.status(),201);
  const coupon=await response.json();assert.equal(coupon.discountType,'buy_x_get_y');
  const cp=customer.page;await cp.goto(customer.origin+'/store/'+bakery.id);
  const add=cp.getByRole('button',{name:/^إضافة عسل تجريبي · عبوة$/});
  await add.click({timeout:60000});await add.click();
  await cp.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  await cp.getByRole('button',{name:'لديك رمز كوبون؟',exact:true}).click();
  await cp.getByLabel('رمز الكوبون').fill(code);
  const quoted=cp.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/me/stores/'+bakery.id+'/coupons/validate');
  await cp.getByRole('button',{name:'تحقق من الكوبون'}).click();
  const quote=await quoted;assert.equal(quote.status(),200);const result=await quote.json();
  assert.ok(result.valid&&result.quantityFingerprint&&result.quantityAllocations[0].rewardQuantity===1);
  await cp.getByText(/عند الإرجاع الجزئي/).waitFor();await audit(cp);
  const submitted=cp.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders');
  await cp.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  const order=await submitted;assert.ok(order.ok(),'Checkout '+order.status());
  const receipt=await order.json();assert.equal(receipt.appliedCoupon.code,code);
  assert.equal(receipt.appliedCoupon.discountMinor,result.discountMinor);
  assert.equal(order.request().postDataJSON().quantityDiscountFingerprint,result.quantityFingerprint);
  const read=await merchant.context.request.get(merchant.origin+'/stores/'+bakery.id+'/orders/'+receipt.id,{
   headers:{'X-Merchant-Context':scope}});
  assert.equal(read.status(),200);
  const campaign=await merchant.context.request.post(merchant.origin+'/stores/'+bakery.id+'/marketing/campaigns',{
   headers:{'X-Merchant-Context':scope,Origin:merchant.origin},
   data:{couponId:coupon.id,title:'حملة مكافأة الكمية '+code,startsAt:new Date(Date.now()-60000).toISOString(),
    endsAt:new Date(Date.now()+86400000).toISOString(),platformOptIn:false}});
  assert.ok(campaign.ok(),'Campaign creation '+campaign.status());
  const campaignId=(await campaign.json()).id;
  const detail=await customer.context.request.get(customer.origin+'/public/stores/'+bakery.id+'/marketing/campaigns/'+campaignId+'?marketplace=false');
  assert.equal(detail.status(),200);
  assert.ok((await detail.json()).quantityOffer);
  await cp.goto(customer.origin+'/store/'+bakery.id);
  const card=cp.getByTestId('marketing-campaign-'+campaignId);
  await card.getByRole('button',{name:'تفاصيل العرض'}).click({timeout:60000});
  await card.getByText(/أصناف الشراء · عسل تجريبي/).waitFor({timeout:60000});
  await audit(cp);
  const operator=await login(browser,'operator','operator');
  await operator.page.goto(operator.origin+'/#/promotions');
  const row=operator.page.getByRole('row').filter({hasText:code});
  await row.getByText('100% للمكافأة',{exact:true}).waitFor({timeout:60000});
  await audit(operator.page);
  console.log('PASS quantity offer authoring, review, checkout, Merchant and Operator readback, campaign terms, RTL and axe; order '+receipt.id);
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
