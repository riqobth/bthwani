// Verify the Policy Center reference and Finance navigation in the local synthetic profile.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {page,origin}=await login(browser,'operator');
  await page.goto(origin+'/#/policies');
  const card=page.locator('.ant-card').filter({hasText:'الفترات المحاسبية والمطابقة'}).first();
  const link=card.getByRole('link',{name:'فتح إقفال الفترات وقيود التسوية'});
  await link.waitFor({timeout:60000});await audit(page,card);
  // Exercise populated readback without permanently closing a financial period.
  await page.route('**/operator/finance/accounting-periods',route=>route.fulfill({
   json:[{id:1,periodKey:'2024-12',startsAt:'2024-12-01T00:00:00Z',endsAt:'2025-01-01T00:00:00Z',
    status:'closed',lockedBy:'1',lockedAt:'2025-01-02T00:00:00Z',lockNote:'اختبار محلي',
    requestId:'00000000-0000-4000-8000-000000000001'}]
  }));
  await page.getByRole('button',{name:'تحديث السياسات'}).click();
  await card.getByText(/آخر فترة مقفلة.*2024-12/).waitFor();
  await page.unroute('**/operator/finance/accounting-periods');
  await page.route('**/operator/finance/accounting-periods',route=>route.fulfill({
   status:403,contentType:'application/json',body:'{}'
  }));
  await page.getByRole('button',{name:'تحديث السياسات'}).click();
  await card.getByText('لا تتوفر صلاحية عرض هذه القاعدة.').waitFor();
  assert.equal(await link.count(),0);
  await page.unroute('**/operator/finance/accounting-periods');
  await page.getByRole('button',{name:'تحديث السياسات'}).click();await link.waitFor();
  await link.click();
  assert.equal(new URL(page.url().split('#')[1],origin).searchParams.get('view'),'accounting-periods');
  await page.getByLabel('الشهر المراد قفله').waitFor({timeout:60000});
  await page.reload();await page.getByLabel('الشهر المراد قفله').waitFor({timeout:60000});
  console.log('PASS accounting period reference, denied read, navigation, reload, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
