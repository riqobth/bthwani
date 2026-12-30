// Verify a fresh purchase and independent product rating in the synthetic profile.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
const customerOrigin='http://customer.localhost:'+port,merchantOrigin='http://merchant.localhost:'+port;
async function login(browser,role,origin){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await(await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const result=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(result.ok()||result.status()===303);
 return context;
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const merchant=await login(browser,'merchant',merchantOrigin);
  const me=await merchant.request.get(merchantOrigin+'/me');
  const merchantScope=me.headers()['x-merchant-context'];assert.match(merchantScope||'',/^[a-f0-9]{64}$/);
  const stores=await(await merchant.request.get(merchantOrigin+'/stores',{headers:{'X-Merchant-Context':merchantScope}})).json();
  const store=stores.find(s=>s.name==='مخبز التجربة');assert.ok(store);
  const context=await login(browser,'customer',customerOrigin),page=await context.newPage();
  page.setDefaultTimeout(60000);
  await page.goto(customerOrigin+'/store/'+store.id);
  await page.getByRole('button',{name:/^إضافة خبز بر · رغيف$/}).click();
  await page.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  const submitted=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders');
  await page.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  const response=await submitted;assert.ok(response.ok());let order=await response.json();
  const customerHeaders=await response.request().allHeaders();
  for(const key of ['cookie','host','content-length','connection'])delete customerHeaders[key];
  const paid=await context.request.post(customerOrigin+'/orders/'+order.id+'/pay',{headers:customerHeaders,
   data:{requestId:require('node:crypto').randomUUID(),terms:{revision:order.revision,totalMinor:order.totalMinor,currency:order.currency}}});
  assert.ok(paid.ok(),'Payment '+paid.status());
  for(const action of ['accept','mark_ready','complete']){
   const r=await merchant.request.post(merchantOrigin+'/stores/'+store.id+'/orders/'+order.id+'/transition',{
    headers:{Origin:merchantOrigin,Referer:merchantOrigin+'/','X-Merchant-Context':merchantScope},data:{action,revision:order.revision}});
   assert.ok(r.ok(),action+' '+r.status());order=await r.json();
  }
  assert.equal(order.status,'completed');
  const read=await context.request.get(customerOrigin+'/me/order-product-ratings/'+order.id);
  assert.ok(read.ok(),String(read.status()));const items=(await read.json()).items;assert.equal(items.length,1);
  const product=items[0].productId;
  await page.goto(customerOrigin+'/?order='+order.id);
  const panel=page.getByTestId('order-product-ratings');
  await panel.getByRole('button',{name:'تقييم المنتج'}).click();
  await panel.getByRole('button',{name:'4 من 5',exact:true}).click();
  await panel.getByRole('button',{name:'حفظ تقييم المنتج'}).click();
  await panel.getByText('تقييمك 4 من 5').waitFor();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  assert.deepEqual(await panel.evaluate(async el=>(await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
  await panel.getByRole('button',{name:'تعديل تقييم المنتج'}).click();
  await panel.getByRole('button',{name:'2 من 5',exact:true}).click();
  await panel.getByRole('button',{name:'حفظ تقييم المنتج'}).click();
  await panel.getByText('تقييمك 2 من 5').waitFor();
  await page.reload();await panel.getByText('تقييمك 2 من 5').waitFor();
  const saved=await(await context.request.get(customerOrigin+'/me/order-product-ratings/'+order.id)).json();
  assert.equal(saved.items[0].productId,product);assert.equal(saved.items[0].revision,'2');
  const summary=await context.request.get(customerOrigin+'/public/offers/'+order.items[0].itemId+'/product-rating');
  assert.ok(summary.ok());const value=await summary.json();assert.equal(value.productId,product);assert.ok(value.count>=1);
  console.log('PASS product purchase, independent rating, edit, readback, public aggregate, RTL and axe',order.id);
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
