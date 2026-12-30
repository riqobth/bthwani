// Run against the disposable synthetic market. Uses the Merchant's Customer identity.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {execFileSync}=require('node:child_process');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH;
const db=process.env.BTHWANI_DB_CONTAINER,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!db||!/^\d+$/.test(port))throw Error('Provide synthetic state, database container, axe path and local port');
const origin='http://customer.localhost:'+port,merchantOrigin='http://merchant.localhost:'+port;
function sql(statement){return execFileSync('docker',['exec',db,'psql','-X','-qAt','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores','-c',statement],{encoding:'utf8'}).trim()}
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
 let product,revision,item;
 try{
  const merchant=await login(browser,'merchant',merchantOrigin);
  const stores=await (await merchant.request.get(merchantOrigin+'/stores')).json();
  const store=stores.find(s=>s.name==='مخبز التجربة');assert.ok(store);
  const context=await login(browser,'merchant',origin),page=await context.newPage();
  page.setDefaultTimeout(60000);
  await page.goto(origin+'/store/'+store.id);
  await page.getByRole('button',{name:/^إضافة خبز بر · رغيف$/}).click();
  await page.getByText('سلة المتجر',{exact:true}).first().waitFor();
  await page.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  const submitted=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders');
  await page.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  const response=await submitted;assert.ok(response.ok());
  const order=await response.json();item=order.items[0].itemId;assert.ok(Number.isSafeInteger(item)&&item>0);
  assert.match(order.items[0].catalogIdentityVersion,/^[a-f0-9]{64}$/);
  const headers=await response.request().allHeaders();
  for(const key of ['cookie','host','content-length','connection'])delete headers[key];
  const preview=await context.request.get(origin+'/orders/'+order.id+'/cancellation/preview',{headers});assert.ok(preview.ok());
  const cancelled=await context.request.post(origin+'/orders/'+order.id+'/cancel',{headers,data:{revision:order.revision}});
  assert.ok(cancelled.ok(),'Cancellation failed '+cancelled.status());
  const info=sql('SELECT p.id||\'|\'||p.revision FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.products p ON p.id=v.product_id WHERE i.id='+item);
  [product,revision]=info.split('|').map(Number);assert.ok(Number.isSafeInteger(product)&&Number.isSafeInteger(revision));
  sql('UPDATE catalog.products SET revision=revision+1 WHERE id='+product);
  await page.goto(origin+'/?orders=1');
  const card=page.getByTestId('customer-history-order-'+order.id);
  await card.waitFor();await card.getByRole('button',{name:'مراجعة إعادة الطلب'}).click();
  await page.getByText('تغيرت تفاصيل الصنف. راجع السعر والوحدة قبل الإضافة.').waitFor();
  assert.equal(await page.getByRole('button',{name:'تأكيد الإضافة إلى السلة'}).isDisabled(),true);
  sql('UPDATE catalog.store_items SET available=false WHERE id='+item);
  await page.getByRole('button',{name:'تحديث توفر المنتجات'}).click();
  await page.getByText('الصنف غير متاح حاليًا.').waitFor();
  sql('UPDATE catalog.store_items SET available=true WHERE id='+item);
  await page.getByRole('button',{name:'تحديث توفر المنتجات'}).click();
  await page.getByRole('button',{name:'اختيار للإضافة'}).click();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  assert.deepEqual(await page.evaluate(async()=>(await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
  await page.getByRole('button',{name:'تأكيد الإضافة إلى السلة'}).click();
  await page.getByText('سلة المتجر',{exact:true}).first().waitFor();
  console.log('PASS captured order identity, changed and unavailable offers, explicit selection, cart, RTL and axe; order '+order.id);
 }finally{
  if(product&&Number.isSafeInteger(revision))sql('UPDATE catalog.products SET revision='+revision+' WHERE id='+product);
  if(item)sql('UPDATE catalog.store_items SET available=true WHERE id='+item);
  await browser.close();
 }
})().catch(e=>{console.error(e.message);process.exitCode=1});
