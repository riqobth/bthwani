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
  await page.goto(origin+'/store/'+store.id);
  await page.getByRole('button',{name:/^إضافة (خبز بر · رغيف|عسل تجريبي · عبوة)$/}).first().click({timeout:60000});
  await page.getByRole('button',{name:/عرض الفاتورة/}).click({timeout:15000});
  await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'كابتن بثواني',exact:true}).click();
  await page.getByRole('button',{name:/على طريقي · طلب إضافي اختياري/}).click();
  const field=page.getByLabel('ما الذي ترغب بإبلاغ الكابتن به؟');
  await field.fill('أخبرني عند الوصول');
  await page.getByText(/لا يشمل شراءً أو رسومًا إضافية/).waitFor();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  if(process.env.BTHWANI_SCREENSHOT_PATH)await page.screenshot({path:process.env.BTHWANI_SCREENSHOT_PATH});
  if(process.env.BTHWANI_AXE_PATH){
   await page.addScriptTag({path:process.env.BTHWANI_AXE_PATH});
   const violations=await page.evaluate(async()=>(await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
   assert.deepEqual(violations,[]);
  }
  await page.getByRole('button',{name:'إزالة طلب على طريقي'}).click();
  assert.equal(await field.count(),0);
  console.log('PASS checkout on-way disclosure, input, removal and RTL');
 }finally{await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1});
