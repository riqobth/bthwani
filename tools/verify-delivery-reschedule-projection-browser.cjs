// Run against a local synthetic customer order eligible for rescheduling.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,id=Number(process.env.ORDER_ID);
const port=process.env.BTHWANI_PORT||'60279',axe=process.env.BTHWANI_AXE_PATH;
if(!state||!Number.isSafeInteger(id)||id<1||!/^\d+$/.test(port)||!axe)throw Error('Synthetic state, order ID, port and axe path required');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1100,height:900}});
 const origin='http://'+role+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}});
 assert.equal(flow.status(),200);
 const data=await flow.json(),csrf_token=data.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(data.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(response.ok()||response.status()===303);
 return {context,origin,page:await context.newPage()};
}
(async()=>{
 const browser=await chromium.launch();
 try{
  const merchant=await login(browser,'merchant');
  await merchant.page.goto(merchant.origin+'/?section=orders');
  await merchant.page.getByLabel('رقم الطلب',{exact:true}).first().fill(String(id));
  await merchant.page.getByRole('button',{name:'البحث برقم الطلب'}).click();
  await merchant.page.getByRole('button',{name:'اقتراح موعد توصيل بديل',exact:true}).click();
  await merchant.page.getByLabel('بداية الموعد (ISO 8601)').fill(new Date(Date.now()+7200000).toISOString());
  await merchant.page.getByLabel('نهاية الموعد (ISO 8601)').fill(new Date(Date.now()+10800000).toISOString());
  await merchant.page.getByLabel('سبب إعادة الجدولة').fill('تأخر تجريبي محلي');
  await merchant.page.getByRole('button',{name:'مراجعة الاقتراح',exact:true}).click();
  await merchant.page.getByRole('button',{name:'إرسال الاقتراح',exact:true}).click();
  await merchant.page.getByText('أُرسل اقتراح الموعد البديل.',{exact:false}).waitFor();
  const customer=await login(browser,'customer');
  await customer.page.goto(customer.origin+'/?order='+id);
  await customer.page.getByRole('button',{name:'مراجعة موعد التوصيل المقترح'}).waitFor();
  assert.equal(await customer.page.locator('html').getAttribute('dir'),'rtl');
  await customer.page.addScriptTag({path:axe});
  const violations=await customer.page.evaluate(async()=>(await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  let writes=0;
  await customer.context.route('**/orders/'+id+'/delivery-reschedule/decision',async route=>{
   writes++;
   const result=await route.fetch();assert.equal(result.status(),200);
   await route.abort('failed');
  });
  await customer.page.getByRole('button',{name:'مراجعة موعد التوصيل المقترح'}).click();
  await customer.page.getByRole('button',{name:'قبول الموعد البديل'}).click();
  await customer.page.getByText('لم تتأكد النتيجة. تحقق من الحالة أو أعد إرسال القرار نفسه.').waitFor();
  await customer.page.reload();
  await customer.page.getByText('تم قبول الموعد البديل وتحديث الطلب.').waitFor();
  assert.equal(writes,1);
  assert.equal(await customer.page.getByRole('button',{name:'مراجعة موعد التوصيل المقترح'}).count(),0);
  console.log('PASS delivery reschedule, RTL, axe and lost-response recovery');
 }finally{await browser.close()}
})().catch(error=>{console.error(error.message);process.exitCode=1});
