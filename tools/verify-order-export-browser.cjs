// Verify Store CSV export against the local synthetic Merchant workspace.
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
  const origin=`http://merchant.localhost:${port}`;
  const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(`${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();await page.goto(origin);
  await page.getByRole('button',{name:'الطلبات',exact:true}).click({timeout:60000});
  const card=page.getByTestId('merchant-order-export');await card.waitFor({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=>(await window.axe.run(document.querySelector('[data-testid="merchant-order-export"]'),
   {runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  await card.getByRole('button',{name:'العملة'}).click();
  const reads=[];context.on('response',r=>{if(r.url().includes('/orders/page'))reads.push(r.url())});
  await card.getByRole('button',{name:'تحضير تصدير جميع الطلبات'}).click();
  await card.getByText('اكتمل تحضير جميع طلبات المتجر. اختر ملفًا للتصدير.').waitFor({timeout:60000});
  assert.ok(reads.some(url=>url.includes('state=all')));
  await card.getByRole('button',{name:/تصدير ملف CSV 1 من/}).click();
  const preview=card.getByRole('button',{name:'إخفاء المعاينة'});await preview.waitFor();
  assert.ok(reads.length>=2);
  const content=await card.innerText();
  assert.match(content,/id,status,handoverMethod,deliveryStatus,deliverySource,totalMinor,itemCount/);
  assert.doesNotMatch(content,/customerPhone|customerEmail|deliveryAddress|recipientPhone/);
  await preview.click();
  await context.route(/\/stores\/\d+\/orders\/page(?:\?|$)/,route=>route.fulfill({
   status:404,contentType:'application/json',body:'{}'}));
  await card.getByRole('button',{name:/تصدير ملف CSV 1 من/}).click();
  await card.getByText('تعذر التحقق من الوصول. أعد تحضير التصدير.').waitFor();
  assert.equal(await card.getByRole('button',{name:/تصدير ملف CSV 1 من/}).count(),0);
  await page.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click();
  await page.getByText('تصدير عروض المتجر',{exact:true}).waitFor({timeout:60000});
  await page.getByRole('button',{name:'تحضير تصدير عروض المتجر'}).click();
  await page.getByRole('button',{name:/معاينة الملف 1 من/}).click({timeout:60000});
  await page.getByRole('button',{name:'إخفاء المعاينة'}).waitFor();
  console.log('PASS catalogue and all-order CSV preparation, column selection, privacy, access recheck, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
