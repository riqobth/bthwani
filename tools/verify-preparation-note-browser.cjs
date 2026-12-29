// Run on the local synthetic market profile. Creates one pickup order and restores the offer permission.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+role+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const result=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(result.ok()||result.status()===303);
 return {context,origin};
}
async function accessibility(page,selector){
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await page.addScriptTag({path:axe});
 const violations=await page.evaluate(async selector=>(await window.axe.run(document.querySelector(selector),{
  runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id),selector);
 assert.deepEqual(violations,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 let restore;
 try{
  const merchant=await login(browser,'merchant'),customer=await login(browser,'customer');
  const stores=await merchant.context.request.get(merchant.origin+'/stores');
  const scope=stores.headers()['x-merchant-context'];
  const bakery=(await stores.json()).find(s=>s.name==='مخبز التجربة');
  assert.ok(bakery&&scope);
  const mp=await merchant.context.newPage();await mp.goto(merchant.origin);
  await mp.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click({timeout:60000});
  await mp.getByRole('button',{name:/^تحرير العرض — خبز بر/}).click();
  await mp.getByRole('button',{name:'ملاحظة تحضير الصنف',exact:true}).click();
  const panel=mp.locator('[data-testid^="offer-preparation-note-"]');
  await panel.getByText('الإعداد الحالي · مسموح',{exact:true}).waitFor();
  await accessibility(mp,'[data-testid^="offer-preparation-note-"]');
  const permission=async(enabled)=>{
   await panel.getByRole('button',{name:enabled?'أؤكد أنه صنف غذائي وأسمح بالملاحظة':'إيقاف الملاحظة',exact:true}).click();
   await panel.getByRole('button',{name:'حفظ الإعداد',exact:true}).click();
   await panel.getByText('تم تأكيد الإعداد وعرض الحالة الحالية.',{exact:true}).waitFor({timeout:30000});
   await panel.getByText(enabled?'الإعداد الحالي · مسموح':'الإعداد الحالي · غير مفعّل',{exact:true}).waitFor();
  }
  // Recover the initial permission even if a later assertion fails.
  const cp=await customer.context.newPage();
  const text='بدون سمسم من فضلك';
  let order;
  const resume=process.env.BTHWANI_PREPARATION_ORDER_ID;
  if(resume){
   assert.match(resume,/^[1-9][0-9]*$/);
   order={id:Number(resume)};
  }else{
  restore=async()=>{await panel.getByText('الإعداد الحالي · غير مفعّل',{exact:true}).waitFor({timeout:3000}).then(()=>permission(true),()=>{});};
  await permission(false);
  await cp.goto(customer.origin+'/store/'+bakery.id);
  await cp.getByRole('button',{name:/^إضافة خبز بر · رغيف$/}).click({timeout:60000});
  const note=cp.getByLabel('ملاحظة تحضير اختيارية · خبز بر · رغيف');
  // Wait for a fresh checkout eligibility response before checking absence.
  await cp.getByText('سلة المتجر',{exact:true}).waitFor();
  assert.equal(await note.count(),0);
  await permission(true);restore=undefined;
  await cp.reload();await note.waitFor({timeout:60000});
  await note.fill(text);
  await accessibility(cp,'[data-testid^="cart-line-"]');
  await cp.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  const responsePromise=cp.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders',{timeout:60000});
  await cp.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
  const response=await responsePromise;assert.ok(response.ok(),'Checkout failed: '+response.status());
  order=await response.json();
  assert.ok(Number.isSafeInteger(order.id)&&order.id>0);
  assert.equal(order.items.find(i=>i.title.includes('خبز بر')).preparationNote,text);
  }
  const cr=await customer.context.request.get(customer.origin+'/orders/'+order.id);
  assert.equal(cr.status(),200);
  assert.equal((await cr.json()).items.find(i=>i.title.includes('خبز بر')).preparationNote,text);
  const mr=await merchant.context.request.get(merchant.origin+'/stores/'+bakery.id+'/orders/'+order.id,{headers:{'X-Merchant-Context':scope}});
  assert.equal(mr.status(),200);
  assert.equal((await mr.json()).items.find(i=>i.title.includes('خبز بر')).preparationNote,text);
  await cp.goto(customer.origin+'/?order='+order.id);
  await cp.getByText('ملاحظة تحضير الصنف · '+text,{exact:true}).waitFor({timeout:60000});
  await mp.getByRole('button',{name:/^الطلبات(?: [0-9]+)?$/}).click();
  await mp.getByLabel('رقم الطلب',{exact:true}).fill(String(order.id));
  await mp.getByRole('button',{name:'البحث برقم الطلب'}).click();
  await mp.getByText('ملاحظة تحضير الصنف · '+text,{exact:true}).waitFor({timeout:60000});
  console.log(resume?'PASS resumed durable Customer/Merchant readback for order '+order.id+', Merchant RTL and axe':
   'PASS Merchant permission off/on, Customer note, pickup order '+order.id+', durable Customer/Merchant readback, RTL and axe');
 }finally{
  try{if(restore)await restore();}finally{await browser.close();}
 }
})().catch(e=>{console.error(e.message);process.exitCode=1});
