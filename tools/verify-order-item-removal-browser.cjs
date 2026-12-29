// Run against a fresh local market with its pending item-removal proposal.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE, port=process.env.BTHWANI_PORT||'60279', order=Number(process.env.ORDER_ID);
if(!state||!process.env.BTHWANI_AXE_PATH||!/^\d+$/.test(port)||!Number.isSafeInteger(order)||order<1)throw Error('Provide synthetic state, axe path, order ID and local port');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+role+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(state+'/'+role+'.txt','utf8').trim().split('\n');
 const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const res=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(res.ok()||res.status()===303);
 return {context,origin,page:await context.newPage()};
}
async function audit(page){
 await page.addScriptTag({path:process.env.BTHWANI_AXE_PATH});
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 const violations=await page.evaluate(async()=>(await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
 assert.deepEqual(violations,[]);
}
(async()=>{
 const b=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const merchant=await login(b,'merchant');
  await merchant.page.goto(merchant.origin+'/?section=orders');
  await merchant.page.getByLabel('رقم الطلب',{exact:true}).first().fill(String(order));
  await merchant.page.getByRole('button',{name:'البحث برقم الطلب'}).click();
  await merchant.page.getByRole('button',{name:'مراجعة اقتراح إزالة أصناف'}).click();
  await merchant.page.getByText('بانتظار موافقة العميل.').waitFor({timeout:60000});
  await audit(merchant.page);
  const customer=await login(b,'customer');
  await customer.page.goto(customer.origin+'/?order='+order);
  await customer.page.getByRole('button',{name:'الموافقة على إزالة الأصناف'}).waitFor({timeout:60000});
  await audit(customer.page);
  await customer.page.getByRole('button',{name:'رفض الإزالة'}).click();
  await customer.page.getByText(/تم رفض تعديل الطلب|تم رفض الإزالة/).first().waitFor({timeout:60000});
  await merchant.page.reload();
  await merchant.page.getByLabel('رقم الطلب',{exact:true}).first().fill(String(order));
  await merchant.page.getByRole('button',{name:'البحث برقم الطلب'}).click();
  await merchant.page.getByRole('button',{name:'اقتراح إزالة أصناف'}).click();
  await merchant.page.getByText('رفض العميل الإزالة.').waitFor({timeout:60000});
  await merchant.page.evaluate(()=>{
   window.merchantEffort={clicks:0,entries:0};
   document.addEventListener('click',()=>window.merchantEffort.clicks++,true);
   document.addEventListener('input',()=>window.merchantEffort.entries++,true);
  });
  await merchant.page.getByRole('button',{name:/عسل تجريبي/}).click();
  await merchant.page.getByLabel('سبب عدم توفر الأصناف').fill('الصنف غير متوفر للتجربة');
  await merchant.page.getByRole('button',{name:'مراجعة الاقتراح'}).click();
  await merchant.page.getByRole('button',{name:'إرسال الاقتراح للعميل'}).click();
  await merchant.page.getByText('بانتظار موافقة العميل.').waitFor({timeout:60000});
  assert.deepEqual(await merchant.page.evaluate(()=>window.merchantEffort),{clicks:3,entries:1});
  await customer.page.reload();
  await customer.page.getByRole('button',{name:'الموافقة على إزالة الأصناف'}).waitFor({timeout:60000});
  await customer.page.evaluate(()=>{
   window.effort={clicks:0,entries:0};
   document.addEventListener('click',()=>window.effort.clicks++,true);
   document.addEventListener('input',()=>window.effort.entries++,true);
  });
  const writes=[];
  await customer.context.route('**/orders/'+order+'/item-removal/decision',async route=>{
   writes.push(route.request().postDataJSON());
   if(writes.length===1){const response=await route.fetch();assert.equal(response.status(),200);return route.abort('failed')}
   return route.continue();
  });
  await customer.page.getByRole('button',{name:'الموافقة على إزالة الأصناف'}).click();
  await customer.page.getByText('لم تتأكد النتيجة. تحقق من الحالة أو أعد إرسال القرار نفسه.').waitFor({timeout:30000});
  assert.deepEqual(await customer.page.evaluate(()=>window.effort),{clicks:1,entries:0});
  await customer.page.reload();
  await customer.page.getByText(/تم قبول تعديل الطلب|تم قبول الإزالة/).first().waitFor({timeout:60000});
  assert.equal(writes.length,1);
  await merchant.page.reload();
  await merchant.page.getByLabel('رقم الطلب',{exact:true}).first().fill(String(order));
  await merchant.page.getByRole('button',{name:'البحث برقم الطلب'}).click();
  await merchant.page.getByRole('button',{name:'مراجعة اقتراح إزالة أصناف'}).click();
  await merchant.page.getByText('وافق العميل على الإزالة.').waitFor({timeout:60000});
  console.log('PASS rejection, merchant proposal, customer consent, lost response recovery and merchant readback, RTL and axe; effort 1 click 0 entries');
 }finally{await b.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
