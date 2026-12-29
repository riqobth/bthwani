// Verify independent Store Management statuses with a local synthetic owner.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH;
if(!state||!axe)throw Error('Provide synthetic state and axe path');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const origin='http://merchant.localhost:'+(process.env.BTHWANI_PORT||'60279');
  const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();await page.goto(origin);
  const card=page.getByTestId('store-publication-status');
  await card.getByRole('button',{name:'إدارة خيارات الظهور'}).waitFor({timeout:60000});
  await card.getByRole('button',{name:'مراجعة اتفاقيات المتجر'}).waitFor();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  assert.deepEqual(await card.evaluate(async node=>(await window.axe.run(node,{
   runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
  await card.getByRole('button',{name:'إدارة خيارات الظهور'}).click();
  await page.getByRole('heading',{name:'إعدادات المتجر',exact:true}).waitFor({timeout:30000});
  let indexFails=0,financeFails=0;
  await context.route('**/stores/*/search-indexing',async route=>{
   if(indexFails++===0)return route.fulfill({status:503,contentType:'application/json',body:'{}'});
   return route.continue();
  });
  await context.route('**/stores/*/agreement-readiness',async route=>{
   if(financeFails++===0)return route.fulfill({status:404,contentType:'application/json',body:'{}'});
   return route.continue();
  });
  await page.goto(origin);
  await card.getByText('تعذر التحقق من إذن الفهرسة.').waitFor({timeout:60000});
  await card.getByText('تفاصيل الاتفاق متاحة لمالك المتجر المخوّل.').waitFor();
  assert.equal(await card.getByRole('button',{name:'مراجعة اتفاقيات المتجر'}).count(),0);
  await card.getByRole('button',{name:'إعادة التحقق من الظهور والاتفاق'}).click();
  await card.getByRole('button',{name:'إدارة خيارات الظهور'}).waitFor();
  await card.getByRole('button',{name:'مراجعة اتفاقيات المتجر'}).waitFor();
  await card.getByRole('button',{name:'مراجعة اتفاقيات المتجر'}).click();
  await page.waitForURL(url=>url.searchParams.get('section')==='finance',{timeout:30000});
  console.log('PASS publication status, scoped denial, retry, repair navigation, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
