// Creates and replies to a synthetic case in the local development profile.
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
const order=Number(process.env.ORDER_ID);
if(!Number.isSafeInteger(order)||order<1)throw Error('Provide a synthetic ORDER_ID');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const customer=await login(browser,'customer'),operator=await login(browser,'operator');
  const created=await customer.context.request.post(customer.origin+'/me/support/cases',{
   headers:{Origin:customer.origin},data:{orderId:order,requestId:randomUUID(),subject:'متابعة الطلب التجريبي',body:'يرجى مراجعة الطلب'}});
  assert.ok(created.ok(),'Create synthetic case '+created.status());
  const record=await created.json();
  const reply=await operator.context.request.post(operator.origin+'/operator/support/cases/'+record.id+'/replies',{
   headers:{Origin:operator.origin},data:{requestId:randomUUID(),body:'تمت مراجعة الطلب التجريبي'}});
  assert.ok(reply.ok(),'Reply to synthetic case '+reply.status());
  const {page,origin}=customer;
  await page.goto(origin);
  const bell=page.getByRole('button',{name:'الإشعارات، توجد إشعارات جديدة'});
  await bell.first().click({timeout:60000});
  const center=page.getByTestId('customer-notification-center');
  const notification=center.getByRole('button',{name:new RegExp('رد جديد · حالة '+record.id+'(?: |$)')});
  await notification.waitFor({timeout:30000});await audit(page,center.getByText('إشعارات الدعم',{exact:true}).locator('..'));
  const readRoute=/\/me\/support\/notifications\/\d+\/read/;
  await page.route(readRoute,route=>route.fulfill({status:503,json:{}}));
  await notification.click();
  await center.getByText('تعذّر تأكيد قراءة الإشعار. حدّث الإشعارات للتحقق.').waitFor();
  assert.equal(new URL(page.url()).searchParams.has('supportCase'),false);
  await page.unroute(readRoute);
  await notification.click();
  await page.getByText('تمت مراجعة الطلب التجريبي',{exact:true}).waitFor({timeout:30000});
  assert.equal(new URL(page.url()).searchParams.get('supportCase'),String(record.id));
  await page.getByRole('button',{name:'العودة إلى الإشعارات'}).click();
  await center.waitFor({timeout:30000});
  console.log('PASS real support notification, failed read recovery, case navigation and return, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
