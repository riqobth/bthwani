const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,port=process.env.BTHWANI_PORT||'60279';
if(!state||!/^\d+$/.test(port))throw Error('Provide synthetic state and local port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:390,height:844}});
  const origin='http://customer.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const stores=await context.request.get(origin+'/public/stores');
  assert.equal(stores.status(),200);
  const store=(await stores.json()).find(s=>s.name==='مخبز التجربة');
  assert.ok(store);
  const page=await context.newPage();
  await page.route('**/public/stores/*/checkout-payment-readiness*',async route=>{
   const response=await route.fetch(),body=await response.json();
   await route.fulfill({response,json:{...body,state:'pickup_cash'}});
  });
  await page.goto(origin+'/store/'+store.id);
  await page.getByRole('button',{name:/^إضافة (خبز بر · رغيف|عسل تجريبي · عبوة)$/}).first().click({timeout:60000});
  await page.getByRole('button',{name:/عرض الفاتورة/}).click({timeout:15000});
  await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();

  await page.getByText('ادفع المبلغ للمتجر عند استلام الطلب.').waitFor();
  await page.getByRole('button',{name:'الدفع نقدًا عند الاستلام',exact:true}).click();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.getByText(/أكّد تفاصيل الطلب والمبلغ النقدي المستحق للمتجر/).waitFor();
  if(process.env.BTHWANI_AXE_PATH){
   await page.addScriptTag({path:process.env.BTHWANI_AXE_PATH});
   const errors=await page.getByTestId('checkout-payment-section').evaluate(async el=>
    (await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
   assert.deepEqual(errors,[]);
  }
  console.log('PASS pickup cash selection, collector disclosure, RTL and axe');
 }finally{await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1});
