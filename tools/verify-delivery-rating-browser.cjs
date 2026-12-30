// Run against a completed synthetic delivery with the local Customer and Captain accounts.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,id=Number(process.env.ORDER_ID);
const axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!Number.isSafeInteger(id)||id<1||!axe||!/^\d+$/.test(port))throw new Error('Synthetic state, order ID and axe path required');
const origin=role=>`http://${role}.localhost:${port}`;
async function login(context,role){
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await context.request.get(origin(role)+'/self-service/login/browser',{headers:{Accept:'application/json'}});
 assert.equal(flow.status(),200);
 const data=await flow.json(),csrf_token=data.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=await context.request.post(origin(role)+'/self-service/login?flow='+encodeURIComponent(data.id),{
  headers:{Accept:'application/json',Origin:origin(role),Referer:origin(role)+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(response.ok()||response.status()===303);
}
async function audit(page,selector){
 await page.addScriptTag({path:axe});
 const violations=await page.evaluate(async selector=>(await window.axe.run(document.querySelector(selector),{
  runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id),selector);
 assert.deepEqual(violations,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const customer=await browser.newContext({locale:'ar',viewport:{width:1400,height:1000}});
  await login(customer,'customer');
  const page=await customer.newPage();
  await page.goto(origin('customer')+'/?order='+id);
  const panel=page.getByTestId('order-delivery-rating');
  await panel.getByRole('button',{name:'5 من 5'}).waitFor({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await audit(page,'[data-testid="order-delivery-rating"]');
  let writes=0,body;
  await customer.route('**/me/order-delivery-ratings/**',async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   writes++;
   if(writes===1){body=route.request().postDataJSON();const response=await route.fetch();assert.equal(response.status(),200);return route.abort('failed')}
   if(writes===2)assert.deepEqual(route.request().postDataJSON(),body);
   return route.continue();
  });
  await panel.getByRole('button',{name:'5 من 5'}).click();
  await panel.getByRole('button',{name:'حفظ تقييم التوصيل'}).evaluate(el=>{el.click();el.click()});
  await panel.getByRole('button',{name:'إعادة محاولة تقييم التوصيل'}).waitFor();
  assert.equal(writes,1);
  await panel.getByRole('button',{name:'إعادة محاولة تقييم التوصيل'}).click();
  await panel.getByText('تقييمك 5 من 5').waitFor();
  assert.equal(writes,2);
  await panel.getByRole('button',{name:'تعديل تقييم التوصيل'}).click();
  await panel.getByRole('button',{name:'4 من 5'}).click();
  await panel.getByRole('button',{name:'حفظ تقييم التوصيل'}).click();
  await panel.getByText('تقييمك 4 من 5').waitFor();
  await page.reload();
  await panel.getByText('تقييمك 4 من 5').waitFor({timeout:60000});
  const captain=await browser.newContext({locale:'ar',viewport:{width:1400,height:1000}});
  await login(captain,'captain');
  const history=await captain.newPage();
  await history.goto(origin('captain')+'/?page=history');
  const card=history.getByTestId('captain-mission-history').getByText(new RegExp(`طلب رقم ${id} · متجر رقم`)).locator('../..');
  await card.getByRole('button',{name:'عرض تقييم التوصيل'}).waitFor({timeout:60000});
  await card.getByRole('button',{name:'عرض تقييم التوصيل'}).click();
  await card.getByText('تقييم التوصيل 4 من 5').waitFor();
  assert.equal(await history.locator('html').getAttribute('dir'),'rtl');
  await audit(history,'[data-testid="captain-mission-history"]');
  console.log('PASS Customer rating, lost response replay, edit, reload, Captain readback, RTL and scoped axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
