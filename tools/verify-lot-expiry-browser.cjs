// Run with --lot-expiry-demo in a disposable local profile.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw new Error('Provide synthetic state, axe path and local port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const origin='http://merchant.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();await page.goto(origin);
  const bell=page.getByRole('button',{name:'الإشعارات'});await bell.waitFor({timeout:60000});await bell.click();
  const card=page.getByTestId('lot-expiry-notifications');
  await card.getByRole('button',{name:'إعداد تنبيه انتهاء الدفعات'}).click({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const audit=async()=>assert.deepEqual(await page.evaluate(async()=>(
   await window.axe.run(document.querySelector('[data-testid="lot-expiry-notifications"]'),{
    runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
  await audit();
  let writes=0;
  await context.route('**/stores/*/lot-expiry-preference',async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   writes++;
   if(writes===1){const response=await route.fetch();assert.equal(response.status(),200);return route.abort('failed')}
   return route.continue();
  });
  const alertsResponse=page.waitForResponse(r=>r.url().includes('/lot-expiry-alerts')&&r.request().method()==='GET');
  await card.getByRole('button',{name:'حفظ تنبيه الدفعات'}).click();
  const alerts=await (await alertsResponse).json();
  const item=alerts.items.find(a=>a.code==='EXPIRY-DEMO');assert.ok(item&&item.measured);
  await card.getByText('الإعداد الحالي يطابق القيمة المطلوبة.').waitFor();
  const open=card.getByRole('button',{name:/فتح مخزون الدفعة EXPIRY-DEMO/});await open.waitFor();
  await audit();await open.click();
  const stock=page.getByTestId('measured-stock-'+item.itemId);
  await stock.getByRole('button',{name:'إدارة مخزون القياس'}).waitFor({timeout:60000});
  await stock.getByRole('button',{name:'حد إعادة الطلب'}).waitFor();
  await bell.click();await card.getByRole('button',{name:/التنبيه مفعّل قبل/}).click();
  await card.getByRole('button',{name:'إيقاف التنبيه'}).click();
  await card.getByText('أُوقفت تنبيهات انتهاء الدفعات.').waitFor();
  assert.equal(writes,2);
  console.log('PASS expiry opt-in, lost-response recovery, stock navigation, disable, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
