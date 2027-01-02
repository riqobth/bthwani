// Read-only local UI check. Readiness is simulated to cover a choice agreement.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,port=process.env.BTHWANI_PORT||'60279',axe=process.env.BTHWANI_AXE_PATH;
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide local synthetic state, axe path and port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:390,height:844}});
  const origin='http://customer.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'customer.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const stores=await (await context.request.get(origin+'/public/stores')).json();
  const store=stores.find(s=>s.name==='مخبز التجربة');assert.ok(store);
  const page=await context.newPage();
  await page.route('**/public/stores/*/checkout-payment-readiness*',async route=>{
   const response=await route.fetch(),body=await response.json();
   await route.fulfill({response,json:{...body,state:'pickup_choice'}});
  });
  await page.goto(origin+'/store/'+store.id);
  const panel=page.getByTestId('measured-offers');
  await page.getByRole('button',{name:'البحث في المنتجات'}).click({timeout:60000});
  const search=page.getByRole('dialog',{name:'بحث منتجات المتجر'});
  await search.getByLabel('عبارة بحث منتجات المتجر').fill('تمر تجريبي بالوزن');
  await search.getByRole('button',{name:/تمر تجريبي بالوزن/}).click({timeout:30000});
  const cash=panel.getByRole('radio',{name:'الدفع نقدًا عند الاستلام',exact:true});
  const mixed=panel.getByRole('radio',{name:'المحفظة والنقد',exact:true});
  const wallet=panel.getByRole('radio',{name:'المحفظة',exact:true});
  await wallet.waitFor();
  assert.equal(await wallet.getAttribute('aria-checked'),'false');
  const confirm=panel.getByRole('button',{name:/^تأكيد طلب القياس/});
  assert.equal(await confirm.isDisabled(),true);
  await cash.click();
  assert.equal(await cash.getAttribute('aria-checked'),'true');
  await mixed.click();
  assert.equal(await confirm.isDisabled(),true);
  await panel.getByLabel('المبلغ من المحفظة').fill('1');
  await panel.getByText(/^المتبقي للمتجر عند الاستلام/).waitFor();
  await wallet.click();
  assert.equal(await wallet.getAttribute('aria-checked'),'true');
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const errors=await panel.evaluate(async el=>(await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(errors,[]);
  console.log('PASS measured payment choice, confirmation gate, RTL and axe');
 }finally{await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1});
