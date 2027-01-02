const { screenshotPath } = require('./browser-artifacts.cjs');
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
  runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>({id:v.id,nodes:v.nodes.map(n=>({target:n.target,summary:n.failureSummary}))}))),[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const merchant=await login(browser,'merchant','merchant');
  const owner=await login(browser,'merchant','customer');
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
  await page.setViewportSize({width:390,height:844});
  let feeMode='positive';
  await page.route('**/service-areas/*/delivery-base-fee',async route=>{
   const response=await route.fetch();
   const fee=await response.json();
   const quote=feeMode==='positive'?{...fee,baseFeeMinor:500,currency:'YER',revision:'1'}:
    feeMode==='mismatch'?{...fee,baseFeeMinor:0,currency:'EUR',revision:'1'}:
    feeMode==='unconfigured'?{...fee,baseFeeMinor:null,currency:null,revision:null}:fee;
   await route.fulfill({response,json:quote});
  });
  await page.goto(owner.origin+'/store/'+bakery.id);
  await page.getByRole('button',{name:/^إضافة (خبز بر · رغيف|عسل تجريبي · عبوة)$/}).first().click({timeout:60000});
  await page.getByRole('button',{name:/عرض الفاتورة/}).click({timeout:15000});
  await page.getByTestId('checkout-price-summary').waitFor({timeout:15000});
  await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'كابتن بثواني',exact:true}).click();
  await page.getByTestId('checkout-price-summary').getByText(/أجرة المنطقة الأساسية .*5\.00 YER/).waitFor();
  await page.getByText('الأجرة الأساسية غير معتمدة للتحصيل بعد. اختر الاستلام أو أعد التحقق من جهة تحمّل الأجرة.').waitFor();
  assert.ok(await page.getByRole('button',{name:/^تأكيد الطلب/}).isDisabled());
  assert.equal(await page.getByText(/^إجمالي الطلب/).count(),0);
  feeMode='mismatch';
  await page.getByRole('button',{name:'إعادة التحقق من الأجرة'}).click();
  await page.getByText('عملة أجرة المنطقة تختلف عن عملة الطلب. أعد التحقق أو اختر الاستلام.').waitFor();
  assert.ok(await page.getByRole('button',{name:/^تأكيد الطلب/}).isDisabled());
  feeMode='unconfigured';
  await page.getByRole('button',{name:'إعادة التحقق من الأجرة'}).click();
  await page.getByTestId('checkout-price-summary').getByText('لا رسوم حاليًا · أجرة المنطقة غير محددة').waitFor();
  await page.getByTestId('checkout-reviewed-amount').getByText('إجمالي الطلب',{exact:true}).waitFor();
  feeMode='normal';
  const storeCaptain=page.getByTestId('checkout-handover-choice').getByRole('button',{name:'كابتن المتجر',exact:true});
  await storeCaptain.click();
  assert.equal(await storeCaptain.getAttribute('aria-pressed'),'true');
  await page.getByText('رسوم التوصيل',{exact:true}).first().waitFor();
  await page.getByRole('button',{name:'لديك رمز كوبون؟',exact:true}).click();
  await page.getByLabel('رمز الكوبون').waitFor();
  await page.getByRole('button',{name:'إخفاء حقل الكوبون',exact:true}).click();
  await page.getByRole('button',{name:'مقارنة الأسعار والميزانية',exact:true}).click();
  await page.getByRole('button',{name:'إخفاء المقارنات',exact:true}).click();
  await page.getByText(/أضف أصنافًا بقيمة .* لبلوغ حد التوصيل/).waitFor({timeout:15000});
  await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  await page.getByTestId('checkout-reviewed-amount').getByText('إجمالي الطلب',{exact:true}).waitFor();
  await page.getByTestId('checkout-price-summary').getByText('الأصناف قبل الخصم',{exact:true}).waitFor();
  await audit(page);
  await page.getByTestId('checkout-price-summary').getByText('الأصناف قبل الخصم',{exact:true}).waitFor();
  assert.ok(await page.getByTestId('checkout-payment-section').count());
  await audit(page);
  await page.screenshot({path:screenshotPath('bthwani-checkout-review-mobile.png')});
  for(const mode of ['cash','mixed']){
   const actor=await login(browser,'merchant','customer');
   const p=await actor.context.newPage();
   await p.setViewportSize({width:390,height:844});
   await p.route('**/public/stores/*/checkout-payment-readiness*',async route=>{
    const response=await route.fetch(),body=await response.json();
    await route.fulfill({response,json:{...body,state:mode}});
   });
   await p.goto(actor.origin+'/store/'+bakery.id);
   await p.getByRole('button',{name:/^إضافة (خبز بر · رغيف|عسل تجريبي · عبوة)$/}).first().click({timeout:60000});
   await p.getByRole('button',{name:/عرض الفاتورة/}).click();
   const choice=p.getByTestId('checkout-handover-choice');
   const storeChoice=choice.getByRole('button',{name:'كابتن المتجر',exact:true});
   await choice.getByText('الدفع النقدي أو المختلط متاح حاليًا مع كابتن بثواني عند التوصيل.').waitFor();
   assert.ok(await storeChoice.isDisabled());
   await choice.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
   await p.getByRole('button',{name:'اختيار كابتن بثواني',exact:true}).click();
   await p.getByTestId(mode==='cash'?'checkout-payment-choice':'checkout-mixed-payment').waitFor();
   await audit(p);
   await actor.context.close();
  }
  console.log('PASS checkout review summary, handover, Arabic RTL and axe');
 } finally { await browser.close(); }
})().catch(error=>{console.error(error);process.exitCode=1});
