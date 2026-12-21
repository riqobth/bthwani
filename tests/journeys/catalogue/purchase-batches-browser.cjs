const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [origin,email,password,storeName,first,second]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  if(/^http:\/\/127\.0\.0\.1:[0-9]+$/.test(origin))await serveFixtureRole(page,origin,'merchant');
  await coverage.start(page,'merchant',origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const inspect=async()=>{
   await openMerchantSection(page,'المنتجات والمخزون',storeName);
   await page.getByRole('button',{name:'أوامر الشراء متعددة الأصناف',exact:true}).click();
   return page.getByTestId('purchase-batches');
  }
  let panel=await inspect();
  await panel.getByRole('button',{name:'عرض الموردين',exact:true}).click();
  await panel.getByRole('button',{name:'مورد دفعات الاختبار',exact:true}).click();
  await panel.getByLabel('كمية '+first).fill('٣');
  await panel.getByRole('button',{name:'إضافة '+first,exact:true}).click();
  await panel.getByLabel('كمية '+second).fill('٥');
  await panel.getByRole('button',{name:'إضافة '+second,exact:true}).click();
  let input,result;
  const path=/\/stores\/\d+\/purchase-batches$/;
  await page.route(path,async route=>{
   if(route.request().method()!=='POST'){await route.continue();return}
   input=route.request().postDataJSON();
   const response=await route.fetch();assert.equal(response.status(),200);
   result=await response.json();await route.abort();
  });
  await panel.getByRole('button',{name:'مراجعة دفعة الشراء',exact:true}).click();
  await panel.getByRole('button',{name:'تأكيد دفعة الشراء',exact:true}).click();
  await panel.getByText('تعذر تأكيد النتيجة. أعد التحقق من الطلب نفسه.',{exact:true}).waitFor();
  await page.unroute(path);
  await coverage.checkpoint(page);await page.reload();panel=await inspect();
  const retry=panel.getByRole('button',{name:'إعادة التحقق من دفعة الشراء المعلقة',exact:true});
  await retry.waitFor();
  const pending=page.waitForResponse(r=>path.test(new URL(r.url()).pathname)&&r.request().method()==='POST');
  await retry.click();const response=await pending;
  assert.equal(response.status(),200);assert.deepEqual(response.request().postDataJSON(),input);
  assert.deepEqual(await response.json(),result);
  await panel.getByText('سُجّل أمر الشراء متعدد الأصناف.',{exact:true}).waitFor();
  await panel.getByRole('button',{name:'فتح استلام '+first,exact:true}).first().click();
  const orders=page.getByTestId('purchase-orders');
  await orders.getByRole('button',{name:'عرض أوامر الشراء',exact:true}).click();
  await orders.getByText(/استُلم 0 من 3/).first().waitFor();
  await orders.getByRole('button',{name:'إلغاء المتبقي',exact:true}).first().click();
  await orders.getByRole('button',{name:'تأكيد إلغاء المتبقي',exact:true}).click();
  await orders.getByText(/أُلغي المتبقي · 3 /).waitFor();
  await coverage.checkpoint(page);await page.reload();panel=await inspect();
  await panel.getByRole('button',{name:'عرض دفعات الشراء',exact:true}).click();
  const cancelled=panel.getByText(new RegExp('^'+first+' · استُلم 0 من 3 .*أُلغي 3'));
  await cancelled.waitFor();
  assert.match(await cancelled.textContent(),/أُلغي 3/);
  assert.equal(await cancelled.locator('..').getByRole('button',{name:'فتح استلام '+first,exact:true}).count(),0);
  await panel.getByRole('button',{name:'فتح استلام '+second,exact:true}).first().waitFor();
  console.log('PASS multi-line purchase, lost-response recovery and cancelled remainder readback');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error('Purchase batches browser:',e.message);process.exitCode=1});
