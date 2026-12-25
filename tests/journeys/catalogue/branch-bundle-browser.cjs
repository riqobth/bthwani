const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
async function verify(){
 const [origin,email,password,storeName,store,output,branch]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  await serveFixtureRole(page,origin,'merchant');
  await coverage.start(page,'merchant',origin);await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const button=name=>page.getByRole('button',{name,exact:true});
  const open=async()=>{
   await openMerchantSection(page,'المنتجات والمخزون',storeName);
   await button('معاينة توفر الحزمة').click();
   await button('عرض المسودات المحفوظة').click();
   await button('تجميع الحزمة حزمة الفرع').click();
  };
  await open();
  await page.getByText('عدد الحزم المقدّر في الموقع · 1',{exact:true}).waitFor();
  await button('تحميل مواقع الفروع').click();
  const previewPath='/stores/'+store+'/bundle-availability/preview';
  await page.route(u=>u.pathname===previewPath,async route=>{
   assert.equal(route.request().postDataJSON().branchId,branch);
   await route.fulfill({status:503,json:{code:'unavailable'}});
  },{times:1});
  await button('فرع التجميع').click();
  await page.getByText('تعذّر حساب التوفر في الموقع المحدد.').waitFor();
  assert.equal(await page.getByText('عدد الحزم المقدّر في الموقع · 1',{exact:true}).count(),0);
  await button('تحديث تقدير الموقع').click();
  await page.getByText('عدد الحزم المقدّر في الموقع · 2',{exact:true}).waitFor();
  await page.getByLabel('البحث عن عرض الناتج').fill(String(output));
  await page.getByRole('button',{name:new RegExp('ناتج التجميع.*'+output)}).click();
  await page.getByLabel('عدد الحزم للتجميع').fill('2');
  await page.getByLabel('رمز دفعة الناتج (اختياري للمكونات المتتبعة)').fill('OUT');
  await button('مراجعة التجميع').click();
  await page.getByText(/سيُخصم المخزون المبيّن.*فرع التجميع/).waitFor();
  const path='/stores/'+store+'/bundle-assemblies';
  let original;
  await page.route(u=>u.pathname===path,async route=>{
   original=route.request().postDataJSON();assert.equal(original.branchId,branch);
   assert.equal((await route.fetch()).status(),200);await route.abort();
  },{times:1});
  await button('تأكيد تسجيل التجميع').click();
  await page.getByText('لم تتأكد النتيجة. أعد تأكيد محاولة التجميع نفسها.').waitFor();
  await coverage.checkpoint(page);await page.reload();await open();
  let retry;
  await page.route(u=>u.pathname===path,async route=>{retry=route.request().postDataJSON();await route.continue()},{times:1});
  const response=page.waitForResponse(r=>new URL(r.url()).pathname===path&&r.request().method()==='POST');
  await button('إعادة تأكيد التجميع').click();
  const receipt=await (await response).json();
  assert.deepEqual(retry,original);assert.equal(receipt.branchId,branch);assert.equal(receipt.lotTrace.output.code,'OUT');
  await page.getByText(/تم تأكيد التجميع.*الدفعة OUT/).waitFor();
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
  console.log('PASS Merchant branch bundle review, tracked assembly and lost response recovery');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
}
verify().catch(e=>{console.error('Branch bundle browser:',e.message);process.exitCode=1});
