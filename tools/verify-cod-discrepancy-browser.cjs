// Run against the local synthetic COD discrepancy scenario.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin=`http://${role}.localhost:${port}`;
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(response.ok()||response.status()===303,'Synthetic login failed');
 const me=await context.request.get(origin+'/me');assert.equal(me.status(),200);
 const scope=me.headers()['x-merchant-context'];assert.match(scope||'',/^[a-f0-9]{64}$/);
 return {context,origin,headers:{Origin:origin,Referer:origin+'/','X-Merchant-Context':scope}};
}
async function accessible(page,element,operator=false){
 if(operator)assert.equal(await element.evaluate(el=>getComputedStyle(el).direction==='rtl'||!!el.closest('[dir="rtl"]')),true);
 else assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await page.addScriptTag({path:axe});
 const violations=await element.evaluate(async el=>(await window.axe.run(el,{
  runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
 assert.deepEqual(violations,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const captain=await login(browser,'captain');
  const response=await captain.context.request.get(captain.origin+'/captain/cod-custody',{headers:captain.headers});
  assert.equal(response.status(),200);const summary=await response.json();
  assert.ok(summary.pendingOrders.length>=2,'Seed two synthetic pending COD orders');
  const [exact,difference]=summary.pendingOrders;
  const page=await captain.context.newPage();await page.goto(captain.origin,{waitUntil:'domcontentloaded',timeout:120000});
  const open=async()=>{await page.getByRole('button',{name:'العهدة',exact:true}).click({timeout:60000});
   const panel=page.getByTestId('captain-cod-custody');await panel.waitFor();return panel};
  let panel=await open();await accessible(page,panel);
  await page.evaluate(()=>{
   window.codEffort={clicks:0,entries:0};
   document.addEventListener('click',()=>window.codEffort.clicks++,true);
   document.addEventListener('input',()=>window.codEffort.entries++,true);
  });
  const exactCard=panel.getByTestId('captain-cod-order-'+exact.orderId);
  await exactCard.getByRole('button',{name:'تأكيد استلام النقد'}).click();
  await exactCard.waitFor({state:'hidden',timeout:30000});
  const exactEffort=await page.evaluate(()=>window.codEffort);
  assert.deepEqual(exactEffort,{clicks:1,entries:0});
  const writes=[];
  await captain.context.route('**/captain/deliveries/*/cod-discrepancy',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   writes.push(route.request().postDataJSON());
   if(writes.length===1){const result=await route.fetch();assert.equal(result.status(),200);return route.abort('failed')}
   return route.continue();
  });
  const card=panel.getByTestId('captain-cod-order-'+difference.orderId);
  await card.getByRole('button',{name:'المبلغ الفعلي مختلف'}).click();
  await card.getByLabel('صافي النقد الذي احتفظت به بعد إعادة الباقي').fill('0');
  await card.getByRole('button',{name:'تسجيل الصافي الفعلي'}).click();
  await panel.getByRole('button',{name:'التحقق من المحاولة نفسها'}).waitFor({timeout:30000});
  const totalEffort=await page.evaluate(()=>window.codEffort);
  assert.deepEqual(totalEffort,{clicks:3,entries:1});
  await page.reload();panel=await open();
  await panel.getByRole('button',{name:'التحقق من المحاولة نفسها'}).click();
  await panel.getByText('فروق النقد قيد المراجعة').waitFor({timeout:30000});
  assert.equal(writes.length,2);assert.deepEqual(writes[0],writes[1]);assert.equal(writes[0].netCashMinor,0);
  const saved=await captain.context.request.get(captain.origin+`/captain/deliveries/${difference.orderId}/cod-discrepancy`,{headers:captain.headers});
  assert.equal(saved.status(),200);assert.equal((await saved.json()).netCashMinor,0);
  const operator=await login(browser,'operator');const op=await operator.context.newPage();await op.goto(operator.origin+'/#/ledger',{waitUntil:'domcontentloaded',timeout:120000});
  const queue=op.locator('.ant-card').filter({hasText:'فروق النقد عند الاستلام'}).last();
  await queue.getByText('#'+difference.orderId,{exact:true}).waitFor({timeout:60000});
  await accessible(op,queue,true);
  await queue.getByRole('button',{name:'مراجعة الإحالة'}).click();
  const referral=queue.getByRole('region',{name:'إحالة فرق النقد للطلب '+difference.orderId});
  await referral.getByLabel('سبب الإحالة').fill('فرق نقد تجريبي يحتاج مراجعة');
  await referral.getByRole('button',{name:'إحالة للمالية'}).click();
  await referral.getByText('أُحيلت للمالية',{exact:false}).waitFor();
  await referral.getByLabel('ملاحظات استلام المالية').fill('استلمت المالية الحالة للمراجعة');
  await referral.getByRole('button',{name:'تأكيد استلام المالية'}).click();
  await referral.getByText('أقرّت المالية بالاستلام',{exact:false}).waitFor();
  const reviews=await operator.context.request.get(operator.origin+`/operator/cod-discrepancies/${difference.orderId}/reviews`,{headers:operator.headers});
  assert.equal(reviews.status(),200);
  assert.deepEqual((await reviews.json()).map(r=>r.action),['finance_acknowledge','refer_to_finance']);
  console.log('PASS exact collection, discrepancy, lost response, reload, replay, operator readback, RTL and axe',
   {exact:exactEffort,discrepancy:{clicks:totalEffort.clicks-exactEffort.clicks,entries:totalEffort.entries-exactEffort.entries}});
 }finally{await browser.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
