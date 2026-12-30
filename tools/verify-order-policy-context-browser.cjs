// Local synthetic order detail. ORDER_ID must identify an accessible order.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
const id=Number(process.env.ORDER_ID);
if(!Number.isSafeInteger(id)||id<1)throw Error('Provide a synthetic ORDER_ID');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {page,origin,context}=await login(browser,'operator');
  const snapshotResponse=page.waitForResponse(r=>r.url().endsWith('/operator/orders/'+id+'/cancellation-policy'));
  await page.goto(origin+'/#/order-monitor?orderId='+id+'&open=1',{waitUntil:'domcontentloaded'});
  const current=page.getByText('سياسة المتابعة الحالية للطلبات الجديدة');
  const link=page.getByRole('link',{name:'إدارة مدد متابعة طلبات المتاجر'});
  await current.waitFor({timeout:60000});
  await page.getByText('سياسة الإلغاء المحفوظة للطلب').waitFor({timeout:30000});
  await page.getByText('سياسة الإلغاء الحالية للطلبات الجديدة').waitFor({timeout:30000});
  const snapshot=await snapshotResponse;
  assert.ok(snapshot.ok());
  const headers=await snapshot.request().allHeaders();
  const snapshotUrl=snapshot.url();
  assert.equal((await context.request.get(snapshotUrl+'?unexpected=1',{headers})).status(),400);
  assert.equal((await context.request.get(snapshotUrl.replace('/orders/'+id+'/','/orders/9007199254740991/'),{headers})).status(),404);
  const anonymous=await browser.newContext();
  assert.ok([401,403].includes((await anonymous.request.get(snapshotUrl)).status()));
  await anonymous.close();
  const cancellationLink=page.getByRole('link',{name:'إدارة سياسة إلغاء طلبات المتاجر'});
  assert.equal(await cancellationLink.getAttribute('href'),'#/order-monitor?view=cancellation-conditions');
  await page.getByText('إصدار السياسة المحفوظ').or(
   page.getByText('لا توجد سياسة متابعة محفوظة لهذا الطلب.')
  ).waitFor({timeout:30000});
  await link.waitFor({timeout:30000});
  assert.equal(await link.getAttribute('href'),'#/order-monitor?view=order-conditions');
  await audit(page,page.locator('.ant-drawer-body'));
  await page.route('**/operator/commerce/order-attention-policy',route=>route.fulfill({
   status:403,contentType:'application/json',body:JSON.stringify({error:'forbidden'})
  }));
  await page.evaluate(()=>window.dispatchEvent(new Event('focus')));
  await page.getByText('لا تتوفر صلاحية عرض سياسة المتابعة الحالية.').waitFor({timeout:30000});
  assert.equal(await link.count(),0);
  await page.route('**/operator/orders/*/cancellation-policy',route=>route.fulfill({
   status:404,contentType:'application/json',body:JSON.stringify({error:'not_found'})
  }));
  await page.evaluate(()=>window.dispatchEvent(new Event('focus')));
  await page.getByText('تعذّر تحميل سياسة الإلغاء.').waitFor({timeout:30000});
  assert.equal(await cancellationLink.count(),0);
  assert.equal(await page.getByText('سياسة الإلغاء المحفوظة للطلب').count(),0);
  await page.unroute('**/operator/orders/*/cancellation-policy');
  await page.getByRole('button',{name:'إعادة تحميل سياسة الإلغاء'}).click();
  await cancellationLink.waitFor({timeout:30000});
  await cancellationLink.click();
  assert.ok(page.url().includes('view=cancellation-conditions'));
  await page.getByText('سياسة إلغاء طلبات المتاجر',{exact:false}).first().waitFor({timeout:30000});
  await page.unroute('**/operator/commerce/order-attention-policy');
  await page.goto(origin+'/#/order-monitor?orderId='+id+'&open=1',{waitUntil:'domcontentloaded'});
  await page.reload({waitUntil:'domcontentloaded'});
  await link.waitFor({timeout:30000});
  await link.click();
  assert.ok(page.url().includes('view=order-conditions'));
  await page.getByText('مدد متابعة طلبات المتاجر',{exact:false}).first().waitFor({timeout:30000});
  console.log('PASS current policy, scoped denial, retry, owner navigation, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
