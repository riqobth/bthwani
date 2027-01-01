// Verify delivery rescheduling across Merchant and Customer, with optional
// assigned-Captain coordination. Check Arabic RTL and axe on each visited role.
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE, port=process.env.BTHWANI_PORT||'60279', order=Number(process.env.ORDER_ID);
if(!state||!process.env.BTHWANI_AXE_PATH||!/^\d+$/.test(port)||!Number.isSafeInteger(order)||order<1)throw Error('Provide synthetic state, axe path, order ID and local port');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin=`http://${role}.localhost:${port}`;
 const [identifier,password]=fs.readFileSync(`${state}/${role}.txt`,'utf8').trim().split('\n');
 const flow=await (await context.request.get(`${origin}/self-service/login/browser`,{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const res=await context.request.post(`${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,{
  headers:{Accept:'application/json',Origin:origin,Referer:`${origin}/`},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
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
  if(process.env.EXPECT_SCHEDULE_BOARD){
   const captain=await login(b,'captain');
   await captain.page.goto(captain.origin);
   await captain.page.getByText('موعد التوصيل المعتمد:').first().waitFor({timeout:60000});
   await audit(captain.page);
   await captain.context.close();
   console.log('PASS accepted window visible on Captain dispatch board, RTL and axe');
   return;
  }
  const futureStart=new Date(Date.now()+2*3600*1000).toISOString();
  const futureEnd=new Date(Date.now()+3*3600*1000).toISOString();
  const merchant=await login(b,'merchant');
  await merchant.page.goto(`${merchant.origin}/?section=orders`);
  await merchant.page.getByLabel('رقم الطلب',{exact:true}).first().fill(String(order));
  await merchant.page.getByRole('button',{name:'البحث برقم الطلب'}).click();
  await merchant.page.getByRole('button',{name:'اقتراح موعد توصيل بديل'}).click();
  if(process.env.EXPECT_EXPIRED_WINDOW){
   await merchant.page.getByText('لم يعد هذا الموعد متاحًا. يمكنك اقتراح موعد آخر.').waitFor();
   assert.equal(await merchant.page.getByText('بانتظار موافقة العميل.').count(),0);
   const [captain,customer]=await Promise.all([login(b,'captain'),login(b,'customer')]);
   await captain.page.goto(captain.origin);
   await captain.page.getByRole('button',{name:'مراجعة تنسيق الموعد'}).click();
   await captain.page.getByText('لم يعد هذا الموعد متاحًا للتنسيق.').waitFor();
   assert.equal(await captain.page.getByRole('button',{name:'تأكيد تنسيق الموعد'}).count(),0);
   await audit(captain.page);

   await customer.page.goto(`${customer.origin}/?orders=1`);
   const card=customer.page.getByTestId(`customer-history-order-${order}`);
   await card.getByRole('button',{name:'مراجعة إعادة جدولة التوصيل'}).click();
   await card.getByText('لم يعد هذا الموعد متاحًا للقبول.').waitFor();
   assert.equal(await card.getByRole('button',{name:'قبول الموعد البديل'}).count(),0);
   assert.equal(await card.getByRole('button',{name:'رفض الموعد البديل'}).count(),0);
   await audit(customer.page);

   const endpoint=`${customer.origin}/orders/${order}/delivery-reschedule`;
   const before=await customer.context.request.get(`${endpoint}/proposal`);
   assert.equal(before.status(),200);
   const proposal=await before.json();
   assert.equal(proposal.state,'stale');
   assert.equal(proposal.deliveryCoordinated,true);
   const attempted=await customer.context.request.post(`${endpoint}/decision`,{
    headers:{Origin:customer.origin},data:{
     requestId:randomUUID(),proposalId:proposal.proposalId,expectedRevision:proposal.expectedRevision,
     accept:true,acceptFeeDelta:false,
    },
   });
   assert.equal(attempted.status(),409);
   const after=await customer.context.request.get(`${endpoint}/proposal`);
   assert.equal(after.status(),200);
   assert.deepEqual(await after.json(),proposal);
   await captain.context.close();
   await customer.context.close();
   console.log('PASS elapsed proposal status, HTTP conflict and readback');
  }
  if(!process.env.REUSE_PROPOSAL){
  await merchant.page.getByLabel('بداية الموعد (ISO 8601)').fill(futureStart);
  await merchant.page.getByLabel('نهاية الموعد (ISO 8601)').fill(futureEnd);
  await merchant.page.getByLabel('سبب إعادة الجدولة').fill('تأخر تجهيز الطلب للتجربة');
  await merchant.page.getByRole('button',{name:'مراجعة الاقتراح'}).click();
  await merchant.page.getByRole('button',{name:'إرسال الاقتراح'}).click();
  }
  await merchant.page.getByText('بانتظار موافقة العميل.').waitFor({timeout:60000});
  await audit(merchant.page);

  if(process.env.CAPTAIN_COORDINATION){
   const captain=await login(b,'captain');
   await captain.page.goto(captain.origin);
   await captain.page.getByRole('button',{name:'مراجعة تنسيق الموعد'}).click();
   await captain.page.getByRole('button',{name:'تأكيد تنسيق الموعد'}).click();
   await captain.page.getByText('تم تأكيد تنسيق الموعد.').waitFor({timeout:60000});
   await audit(captain.page);
  }

  const customer=await login(b,'customer');
  await customer.page.goto(`${customer.origin}/?orders=1`);
  const card=customer.page.getByTestId(`customer-history-order-${order}`);
  await card.getByRole('button',{name:'مراجعة موعد التوصيل المقترح'}).click();
  await customer.page.getByRole('button',{name:'رفض الموعد البديل'}).waitFor({timeout:60000});
  await audit(customer.page);
  if(process.env.CAPTAIN_COORDINATION){
   await customer.page.getByRole('button',{name:'قبول الموعد البديل'}).click();
   await card.getByRole('button',{name:'مراجعة إعادة جدولة التوصيل'}).click({timeout:60000});
   await card.getByText('تم قبول الموعد البديل وتطبيقه على الطلب.').waitFor({timeout:60000});
  }else{
   await customer.page.getByRole('button',{name:'رفض الموعد البديل'}).click();
   await card.getByText(/تم رفض الموعد البديل/).first().waitFor({timeout:15000});
  }
  console.log('PASS delivery reschedule proposal, decision, RTL and axe');
 }finally{await b.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
