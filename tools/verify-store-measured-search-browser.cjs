// Run with a fresh local daily market and the Customer web application.
const assert=require('node:assert/strict'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!axe||!/^\d+$/.test(port))throw Error('Provide axe path and local port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const origin='http://customer.localhost:'+port;
  const stores=await (await context.request.get(origin+'/public/stores')).json();
  const store=stores.find(s=>s.name==='مخبز التجربة');assert.ok(store);
  const page=await context.newPage();
  await page.goto(origin+'/store/'+store.id);
  await page.getByRole('button',{name:'البحث في المنتجات'}).click({timeout:60000});
  const dialog=page.getByRole('dialog',{name:'بحث منتجات المتجر'}),input=dialog.getByLabel('عبارة بحث منتجات المتجر');
  let fail=true;
  await context.route('**/public/stores/*/variable-offers?*',route=>{
   if(fail&&new URL(route.request().url()).searchParams.has('q')){
    fail=false;return route.fulfill({status:503,contentType:'application/json',body:'{}'});
   }
   return route.continue();
  });
  await input.fill('تمر تجريبي بالوزن');
  await dialog.getByText('تعذّر تحميل نتائج عروض القياس.').waitFor({timeout:30000});
  await dialog.getByRole('button',{name:'إعادة تحميل عروض القياس'}).click();
  const result=dialog.getByRole('button',{name:/تمر تجريبي بالوزن/});
  await result.waitFor({timeout:30000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const violations=await dialog.evaluate(async node=>(await window.axe.run(node,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  await input.fill('منتج غير موجود للاختبار');
  await result.waitFor({state:'hidden',timeout:30000});
  await input.fill('تمر تجريبي بالوزن');await result.click({timeout:30000});
  await page.getByText('اختر موقع الاستلام والمقدار المطلوب. يُحسب السعر دون تقريب.').waitFor({timeout:30000});
  console.log('PASS measured Store search, failure/retry, changed query, details, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
