// Run against a fresh local --cod-discrepancy-demo synthetic profile.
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
  const c=await login(browser,'customer'),op=await login(browser,'operator'),m=await login(browser,'merchant');
  const orders=await(await c.context.request.get(c.origin+'/orders',{headers:c.headers})).json();
  let order;
  for(const candidate of orders.filter(o=>o.status==='completed')){
   const r=await c.context.request.get(c.origin+'/me/order-store-ratings/'+candidate.id,{headers:c.headers});
   if(r.ok()&&(await r.json()).score===null){order=candidate;break}
  }
  assert.ok(order,'Seed a completed unrated synthetic order');
  const first='مراجعة تجريبية أولى '+order.id;
  const page=await c.context.newPage();await page.goto(c.origin+'/?order='+order.id,{waitUntil:'domcontentloaded',timeout:120000});
  await page.getByRole('button',{name:'4 من 5',exact:true}).click({timeout:60000});
  await page.getByRole('button',{name:'مراجعة التقييم'}).click();
  await page.getByRole('button',{name:'تأكيد التقييم'}).click();
  await page.getByLabel('نص المراجعة').fill(first,{timeout:30000});
  await page.getByRole('button',{name:'مراجعة النص قبل الإرسال'}).click();
  await page.getByRole('button',{name:'تأكيد إرسال المراجعة'}).click();
  await page.getByText('بانتظار مراجعة المشغل').waitFor();
  const operator=await op.context.newPage();await operator.goto(op.origin+'/#/content-reviews',{waitUntil:'domcontentloaded',timeout:120000});
  const row=operator.locator('.ant-card').filter({hasText:first}).last();
  await row.waitFor({timeout:60000});await row.getByLabel('سبب القرار الداخلي').fill('مراجعة تجريبية');
  await row.getByRole('button',{name:'نشر المراجعة'}).click();await row.waitFor({state:'hidden',timeout:30000});
  const store=await(await c.context.request.get(c.origin+'/public/stores/'+order.storeId)).json();
  const merchant=await m.context.newPage();await merchant.goto(m.origin,{waitUntil:'domcontentloaded',timeout:120000});
  await merchant.getByRole('button',{name:'تغيير المتجر',exact:true}).click({timeout:90000});
  await merchant.getByTestId('merchant-header-menu').getByRole('button',{name:store.name,exact:true}).click({timeout:60000});
  await merchant.getByRole('button',{name:'المراجعات',exact:true}).click();
  await merchant.getByRole('button',{name:'مراجعات المتجر',exact:true}).click();
  const reviewCard=merchant.getByText(first,{exact:true}).locator('..');
  await reviewCard.getByRole('button',{name:'الرد على المراجعة'}).click({timeout:60000});
  await reviewCard.getByLabel('رد المتجر المنشور').fill('شكرًا لزيارتكم');
  await reviewCard.getByRole('button',{name:'مراجعة الإرسال'}).click();
  await reviewCard.getByRole('button',{name:'تأكيد الإرسال'}).click();
  await merchant.getByText('رد المتجر: شكرًا لزيارتكم').waitFor();
  await reviewCard.getByRole('button',{name:'الإبلاغ عن المراجعة'}).click();
  await reviewCard.getByLabel('سبب البلاغ للمشغل').fill('بلاغ تجريبي للمراجعة');
  await reviewCard.getByRole('button',{name:'مراجعة الإرسال'}).click();
  await reviewCard.getByRole('button',{name:'تأكيد الإرسال'}).click();
  await merchant.getByText('أُرسل البلاغ للمشغل.').waitFor();
  await accessible(merchant,merchant.locator('body'));
  await operator.getByRole('button',{name:'بلاغات المتاجر'}).click();
  const report=operator.locator('.ant-card').filter({hasText:'بلاغ تجريبي للمراجعة'}).last();
  await report.waitFor({timeout:30000});
  await report.getByLabel('نتيجة مراجعة البلاغ').fill('تمت المراجعة');
  await report.getByRole('button',{name:'تسجيل مراجعة البلاغ'}).click();
  await report.getByText('تمت المراجعة', {exact:false}).waitFor();
  await page.reload({waitUntil:'domcontentloaded',timeout:120000});await page.getByRole('button',{name:'تعديل المراجعة'}).waitFor({timeout:60000});
  await page.evaluate(()=>{window.reviewEffort={clicks:0,entries:0};document.addEventListener('click',()=>window.reviewEffort.clicks++,true);document.addEventListener('input',()=>window.reviewEffort.entries++,true)});
  await page.getByRole('button',{name:'تعديل المراجعة'}).click();
  await page.getByLabel('نص المراجعة').fill('مراجعة تجريبية معدلة');
  await page.getByRole('button',{name:'مراجعة النص قبل الإرسال'}).click();
  await page.getByRole('button',{name:'تأكيد إرسال المراجعة'}).click();
  await page.getByText('بانتظار مراجعة المشغل').waitFor();
  const effort=await page.evaluate(()=>window.reviewEffort);assert.deepEqual(effort,{clicks:3,entries:1});
  const publicPage=await(await c.context.request.get(c.origin+'/public/stores/'+order.storeId+'/reviews')).json();
  assert.ok(publicPage.items.some(v=>v.body===first));
  assert.ok(!publicPage.items.some(v=>v.body==='مراجعة تجريبية معدلة'));
  await accessible(page,page.locator('body'));await accessible(operator,operator.locator('body'),true);
  await page.getByRole('button',{name:'سحب المراجعة'}).click();
  await page.getByRole('button',{name:'تأكيد سحب المراجعة'}).click();
  await page.getByText('سُحبت المراجعة').waitFor();
  const after=await(await c.context.request.get(c.origin+'/public/stores/'+order.storeId+'/reviews')).json();
  assert.ok(!after.items.some(v=>v.body===first));
  console.log('PASS review creation, moderation, merchant reply/report, edit, withdrawal, RTL and axe',effort);
 }finally{await browser.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
