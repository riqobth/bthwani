// Verify a product gift using the synthetic Merchant customer identity.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH;
const db=process.env.BTHWANI_DB_CONTAINER,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!db||!/^\d+$/.test(port))throw Error('Provide synthetic state, database container, axe path and local port');
const origin='http://customer.localhost:'+port,merchantOrigin='http://merchant.localhost:'+port;
async function login(browser,role,host){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await (await context.request.get(host+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const result=await context.request.post(host+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:host,Referer:host+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(result.ok()||result.status()===303);
 return context;
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const merchant=await login(browser,'merchant',merchantOrigin);
  const stores=await (await merchant.request.get(merchantOrigin+'/stores')).json();
  const store=stores.find(s=>s.name==='مخبز التجربة');assert.ok(store);
  const context=await login(browser,'merchant',origin),page=await context.newPage();
  page.setDefaultTimeout(60000);
  await page.goto(origin+'/store/'+store.id);
  await page.getByRole('button',{name:/^إضافة خبز بر · رغيف$/}).click();
  await page.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  await page.getByRole('button',{name:'إضافة خيار هدية المنتجات'}).click();
  await page.getByRole('textbox',{name:'رسالة شخصية اختيارية لمستلم الهدية'}).fill('كل عام وأنت بخير');
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  assert.deepEqual(await page.evaluate(async()=>(await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
  const submitted=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders');
  await page.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  const response=await submitted;assert.ok(response.ok());
  const order=await response.json();assert.deepEqual(order.gift,{message:'كل عام وأنت بخير'});assert.equal(order.giftReceiptAvailable,true);
  await page.goto(origin+'/?order='+order.id);
  const downloadPromise=page.waitForEvent('download');
  await page.getByRole('button',{name:'تنزيل إيصال الهدية'}).click();
  const download=await downloadPromise;
  const content=fs.readFileSync(await download.path(),'utf8');
  assert.ok(content.includes('كل عام وأنت بخير')&&content.includes('خبز بر'));
  assert.ok(!content.includes('YER')&&!content.includes('USD')&&!content.includes('الإجمالي')&&!content.includes('رقم الطلب'));
  const headers=await response.request().allHeaders();
  for(const key of ['cookie','host','content-length','connection'])delete headers[key];
  const preview=await context.request.get(`${origin}/orders/${order.id}/cancellation/preview`,{headers});
  assert.ok(preview.ok());
  const cancelled=await context.request.post(`${origin}/orders/${order.id}/cancel`,{headers,data:{revision:order.revision}});
  assert.ok(cancelled.ok());
  const read=await context.request.get(`${origin}/orders/${order.id}`,{headers});
  assert.ok(read.ok());assert.equal((await read.json()).giftReceiptAvailable,false);
  console.log(`PASS product gift checkout, price-free receipt, cancellation, Arabic RTL and axe; order ${order.id}`);
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
