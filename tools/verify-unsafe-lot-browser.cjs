// Run once on a fresh local --unsafe-lot-demo scenario.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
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
  await page.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click({timeout:60000});
  await page.getByRole('button',{name:'عروض القياس المتغير'}).click({timeout:60000});
  await page.getByRole('button',{name:/مخزون القياس —/}).first().click({timeout:60000});
  const measured=page.getByTestId(/^measured-stock-/).first();
  const manage=measured.getByRole('button',{name:'إدارة مخزون القياس'});
  if(await manage.getAttribute('aria-expanded')!=='true')await manage.click();
  const card=measured.getByTestId('stock-lot-panel');
  await card.getByRole('button',{name:'أرصدة الدفعات المسجلة'}).click();
  await card.getByRole('button',{name:'تحديث أرصدة الدفعات'}).click();
  const lot=card.getByText(/UNSAFE-DEMO/);await lot.waitFor({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=>(await window.axe.run(document.querySelector('[data-testid="stock-lot-panel"]'),
   {runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  const writes=[];
  await context.route('**/stock/unsafe-lot-stops',async route=>{
   writes.push(route.request().postDataJSON());
   if(writes.length===1){const response=await route.fetch();assert.equal(response.status(),200);return route.abort('failed')}
   return route.continue();
  });
  await card.getByTestId(/^stock-lot-row-/).filter({hasText:'UNSAFE-DEMO'})
   .getByRole('button',{name:'إيقاف بيع دفعة غير آمنة'}).click();
  await card.getByRole('textbox',{name:'سبب تأكيد عدم سلامة الدفعة'}).fill('اختبار سلامة تجريبي');
  await card.getByRole('button',{name:'مراجعة إيقاف البيع'}).click();
  await card.getByRole('button',{name:'تأكيد إيقاف البيع'}).click();
  await card.getByRole('button',{name:'إعادة التحقق من إيقاف البيع'}).click({timeout:30000});
  await card.getByText(/تأكد إيقاف بيع الدفعة/).waitFor();
  assert.equal(writes.length,2);assert.deepEqual(writes[0],writes[1]);
  await card.getByRole('button',{name:'تحديث أرصدة الدفعات'}).click();
  await card.getByText('بيع الدفعة موقوف في جميع المواقع').waitFor();
  console.log('PASS unsafe lot stop, lost response replay, durable readback, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
