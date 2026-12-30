// Local synthetic profile only. Store 1 needs a temporary commission publisher
// grant. Remove the grant and restore the original rate after the run.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');

(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {page,origin}=await login(browser,'operator');
  await page.goto(origin+'/#/policies',{waitUntil:'domcontentloaded',timeout:120000});
  await page.getByRole('button',{name:'تحديث السياسات'}).waitFor({timeout:60000});
  const parcel=page.locator('.ant-card').filter({has:page.getByRole('link',{name:'فتح شروط خدمة وصل لي'})}).first();
  await parcel.getByRole('link',{name:'فتح شروط خدمة وصل لي'}).waitFor({timeout:60000});
  assert.equal(await parcel.getByRole('button',{name:'إنشاء إصدار سياسة'}).count(),0);
  await audit(page,parcel);
  await page.route('**/operator/logistics/parcel-policy',route=>route.fulfill({
   status:403,contentType:'application/json',body:JSON.stringify({error:'forbidden'})
  }));
  await page.getByRole('button',{name:'تحديث السياسات'}).click();
  const denied=page.getByText('لا تتوفر صلاحية عرض هذه القاعدة.').first();
  await denied.waitFor({timeout:30000});
  assert.equal(await page.getByRole('link',{name:'فتح شروط خدمة وصل لي'}).count(),0);
  await page.unroute('**/operator/logistics/parcel-policy');
  await page.getByRole('button',{name:'تحديث السياسات'}).click();
  await page.getByRole('link',{name:'فتح شروط خدمة وصل لي'}).click({timeout:30000});
  await page.getByRole('button',{name:'إنشاء إصدار سياسة'}).waitFor({timeout:60000});
  assert.ok(page.url().includes('/logistics?view=service-conditions'));
  await page.getByRole('button',{name:'إنشاء إصدار سياسة'}).click();
  await page.getByRole('button',{name:'إلغاء المسودة'}).click();
  await page.goto(origin+'/#/policies?storeId=999999999999',{waitUntil:'domcontentloaded'});
  await page.getByText('المتجر المطلوب غير متاح لهذا الحساب.').waitFor({timeout:60000});
  assert.equal(await page.getByRole('link',{name:'فتح إدارة عمولات المتاجر'}).count(),0);
  await page.goto(origin+'/#/policies?storeId=1',{waitUntil:'domcontentloaded'});
  const commissionLink=page.getByRole('link',{name:'فتح إدارة عمولات المتاجر'});
  await commissionLink.waitFor({timeout:60000});
  assert.ok((await commissionLink.getAttribute('href')).includes('storeId=1'));
  await commissionLink.click();
  await page.locator('#commission-bps').waitFor({timeout:60000});
  assert.ok(page.url().includes('/ledger?view=commissions&storeId='));
  const current=await page.getByText(/العمولة الحالية/).first().innerText();
  const match=current.match(/([0-9]+(?:\.[0-9]+)?)/);
  assert.ok(match);const original=Math.round(Number(match[1])*100);
  const input=page.locator('#commission-bps');
  await input.fill(String(original===5000?4999:original+1));
  const requests=[];
  await page.route('**/operator/stores/*/commission-policy',async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   requests.push(route.request().postDataJSON());
   if(requests.length===1){const response=await route.fetch();assert.ok(response.ok());await route.abort('failed')}
   else await route.continue();
  });
  await page.getByRole('button',{name:'حفظ العمولة'}).click();
  await page.getByRole('button',{name:'تأكيد النشر'}).click();
  await page.getByRole('button',{name:'التحقق من الطلب نفسه'}).waitFor({timeout:30000});
  await page.reload({waitUntil:'domcontentloaded'});
  await page.getByRole('button',{name:'التحقق من الطلب نفسه'}).click({timeout:60000});
  await page.getByText('تم تأكيد طلب العمولة. يجري تحميل السياسة الحالية.').waitFor({timeout:30000});
  assert.equal(requests.length,2);assert.deepEqual(requests[0],requests[1]);
  await input.fill(String(original));
  await page.getByRole('button',{name:'حفظ العمولة'}).click();
  const restored=page.waitForResponse(r=>r.url().endsWith('/commission-policy')&&r.request().method()==='PUT');
  await page.getByRole('button',{name:'تأكيد النشر'}).click();assert.ok((await restored).ok());
  console.log('PASS policy ownership, scoped denial, navigation, commission recovery and Arabic RTL/axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
