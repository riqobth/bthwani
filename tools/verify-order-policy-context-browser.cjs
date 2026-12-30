// Local synthetic order detail. ORDER_ID must identify an accessible order.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
const id=Number(process.env.ORDER_ID);
if(!Number.isSafeInteger(id)||id<1)throw Error('Provide a synthetic ORDER_ID');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {page,origin}=await login(browser,'operator');
  await page.goto(origin+'/#/order-monitor?orderId='+id+'&open=1',{waitUntil:'domcontentloaded'});
  const current=page.getByText('سياسة المتابعة الحالية للطلبات الجديدة');
  const link=page.getByRole('link',{name:'إدارة مدد متابعة طلبات المتاجر'});
  await current.waitFor({timeout:60000});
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
  await page.unroute('**/operator/commerce/order-attention-policy');
  await page.getByRole('button',{name:'إعادة تحميل السياسة'}).click();
  await link.waitFor({timeout:30000});
  await link.click();
  assert.ok(page.url().includes('view=order-conditions'));
  await page.getByText('مدد متابعة طلبات المتاجر',{exact:false}).first().waitFor({timeout:30000});
  console.log('PASS current policy, scoped denial, retry, owner navigation, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
