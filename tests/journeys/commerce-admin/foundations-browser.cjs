const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');

async function verify(){
 const [origin,merchant,customer,operator,storeId,itemId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 const open=async(role,credentials,route,observe=()=>{})=>{
  const page=await browser.newPage({viewport:{width:role==='merchant'||role==='operator'?1280:390,height:850}});
  observe(page);
  await serveFixtureRole(page,origin,role);
  await coverage.start(page,role,origin);
  await page.goto(origin+route);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  return page;
 };
 try{
  const merchantReads=[];
  const seller=await open('merchant',merchant,'/',page=>page.on('request',request=>{
   const path=new URL(request.url()).pathname;
   if(request.method()==='GET'&&/\/stores\/\d+\/(coupons|staff)$/.test(path))merchantReads.push(path);
  }));
  const click=(page,name)=>page.getByRole('button',{name,exact:true}).click();
  await seller.getByRole('button',{name:'العروض والكوبونات',exact:true}).waitFor();
  assert.deepEqual(merchantReads,[],'Inactive Merchant sections must not load');
  const couponsRead=seller.waitForResponse(response=>response.request().method()==='GET'&&/\/stores\/\d+\/coupons$/.test(new URL(response.url()).pathname));
  await click(seller,'العروض والكوبونات');
  await couponsRead;
  assert.equal(merchantReads.filter(path=>path.endsWith('/staff')).length,0,'Opening coupons must not load staff');
  await seller.getByLabel('رمز الكوبون',{exact:true}).fill('BROWSER10');
  await seller.getByLabel('عنوان العرض',{exact:true}).fill('خصم واجهة تجريبي');
  await seller.getByLabel('نسبة الخصم (%)',{exact:true}).fill('١٠');
  await click(seller,'إنشاء الكوبون');
  await seller.getByText('تم إنشاء الكوبون BROWSER10 بنجاح.',{exact:true}).waitFor();

  const buyer=await open('customer',customer,'/?account=1');
  await buyer.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
  let orderWrites=0;
  await buyer.route('**/orders',route=>route.request().method()==='POST'?(orderWrites++,route.abort()):route.continue());
  await coverage.finish(buyer);
  await coverage.start(buyer,'customer',origin);
  await buyer.goto(origin+'/store/'+storeId);
  await buyer.getByTestId('market-offer-'+itemId).getByRole('button',{name:/^إضافة /}).click();
  await buyer.getByLabel('رمز الكوبون',{exact:true}).fill('BROWSER10');
  await click(buyer,'تحقق من الكوبون');
  await buyer.getByText('كوبون صالح: خصم واجهة تجريبي',{exact:true}).waitFor();
  await buyer.getByText(/سيُطبَّق الخصم تلقائيًا عند تأكيد الطلب/).waitFor();
  assert.equal(orderWrites,0);

  const previewPath='/public/stores/'+storeId+'/coupons/validate';
  const previewRequest=r=>new URL(r.url()).pathname===previewPath&&r.method()==='POST';
  const requested=buyer.waitForRequest(previewRequest);
  let release;
  const held=new Promise(resolve=>{release=resolve;});
  await buyer.route(u=>u.pathname===previewPath,async route=>{
   const original=await route.fetch();
   await held;
   await route.fulfill({response:original});
  },{times:1});
  try {
   await click(buyer,'تحقق من الكوبون');
   const subtotal=(await requested).postDataJSON().subtotalMinor;
   await buyer.getByTestId('market-offer-'+itemId).getByRole('button',{name:/^إضافة /}).click();
   const delayed=buyer.waitForResponse(r=>previewRequest(r.request())&&r.status()===200);
   release();
   await delayed;
   await buyer.getByRole('button',{name:'تحقق من الكوبون',exact:true}).waitFor();
   await buyer.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
   assert.equal(await buyer.getByText('كوبون صالح: خصم واجهة تجريبي',{exact:true}).count(),0,'A late result must not quote the old basket');
   await buyer.route(u=>u.pathname===previewPath,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
   await click(buyer,'تحقق من الكوبون');
   await buyer.getByText('تعذّر التحقق من الكوبون الآن. أعد المحاولة.',{exact:true}).waitFor();
   const fresh=buyer.waitForResponse(r=>previewRequest(r.request())&&r.status()===200);
   await click(buyer,'تحقق من الكوبون');
   const current=await fresh;
   assert.equal(current.request().postDataJSON().subtotalMinor,subtotal*2);
   const discount=await current.json();
   assert.equal(discount.discountMinor,Math.floor(subtotal*2/10));
   await buyer.getByText('كوبون صالح: خصم واجهة تجريبي',{exact:true}).waitFor();
   assert.equal(orderWrites,0);
  } finally { release(); }
  console.log('PASS coupon preview discards the old basket after a quantity change and retries a reading failure');

  const otherTab=await open('merchant',merchant,'/');
  await click(otherTab,'العروض والكوبونات');
  await click(otherTab,'إيقاف');
  await otherTab.getByText('تم إيقاف الكوبون BROWSER10.',{exact:true}).waitFor();
  const stale=seller.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/state')&&r.request().method()==='POST');
  await click(seller,'إيقاف');
  assert.equal((await stale).status(),409);
  await seller.getByText('تغيّرت حالة الكوبون. تم تحديث القائمة.',{exact:true}).waitFor({timeout:5000});
  await seller.getByRole('button',{name:'إيقاف',exact:true}).waitFor({state:'hidden'});
  await click(buyer,'تحقق من الكوبون');
  await buyer.getByText('هذا الكوبون متوقف حاليًا.',{exact:true}).waitFor();
  assert.equal(orderWrites,0);

  await click(seller,'الموظفون');
  await seller.getByLabel('رقم الشخص (الموظف)',{exact:true}).fill('٢');
  await click(seller,'حفظ صلاحية الموظف');
  await seller.getByText(/تم حفظ صلاحية «.+» للموظف #2\./).waitFor();
  await click(seller,'سحب الصلاحية');
  await click(seller,'إلغاء');
  await seller.getByRole('button',{name:'سحب الصلاحية',exact:true}).waitFor();
  await click(seller,'سحب الصلاحية');
  await click(otherTab,'الموظفون');
  await otherTab.getByLabel('رقم الشخص (الموظف)',{exact:true}).fill('٢');
  await click(otherTab,'مدير متجر');
  await click(otherTab,'حفظ صلاحية الموظف');
  await otherTab.getByText('تم حفظ صلاحية «مدير متجر» للموظف #2.',{exact:true}).waitFor();
  await click(seller,'تأكيد السحب');
  await seller.getByText('تغيّرت بيانات الموظف. تم تحديث القائمة.',{exact:true}).waitFor();
  await seller.getByRole('button',{name:'تأكيد السحب',exact:true}).waitFor({state:'hidden'});
  await click(seller,'سحب الصلاحية');
  await click(seller,'تأكيد السحب');
  await seller.getByText('تم سحب صلاحية الموظف #2.',{exact:true}).waitFor();
  await seller.getByText('مسحوبة',{exact:true}).waitFor();
  console.log('PASS Merchant coupon creation, Customer read-only discount and staff grant/revocation');
  const captain=await open('captain',operator,'/?page=vehicle');
  await captain.getByText('بانتظار مراجعة المشغل',{exact:true}).waitFor();
  await captain.getByLabel('رقم اللوحة',{exact:true}).fill('FLEET77');
  await click(captain,'تحديث بيانات المركبة');
  await captain.getByText('تم حفظ بيانات المركبة وإرسالها للمراجعة.',{exact:true}).waitFor();
  const review=await open('operator',operator,'/#/fleet');
  const vehicle=review.getByRole('row').filter({has:review.getByText(/FLEET77/)});
  await vehicle.getByRole('button',{name:'رفض',exact:true}).click();
  const dialog=review.getByRole('dialog');
  await dialog.getByPlaceholder('اذكر سبب رفض المركبة بوضوح').fill('اللوحة تحتاج مراجعة');
  await captain.getByLabel('اللون',{exact:true}).fill('أزرق');
  const edited=captain.waitForResponse(r=>new URL(r.url()).pathname==='/captain/vehicle'&&r.request().method()==='PUT');
  await click(captain,'تحديث بيانات المركبة');
  assert.equal((await edited).status(),200);
  await dialog.getByRole('button',{name:'تأكيد الرفض',exact:true}).click();
  await review.getByText('تغيّرت بيانات المركبة. تم تحديث القائمة.',{exact:true}).waitFor();
  await dialog.waitFor({state:'hidden'});
  await vehicle.getByText(/أزرق/).waitFor();
  await vehicle.getByRole('button',{name:'رفض',exact:true}).click();
  await dialog.getByPlaceholder('اذكر سبب رفض المركبة بوضوح').fill('اللوحة تحتاج مراجعة');
  await dialog.getByRole('button',{name:'تأكيد الرفض',exact:true}).click();
  await vehicle.getByText('مرفوضة',{exact:true}).waitFor();
  await click(captain,'تحديث الحالة');
  await captain.getByText('ملاحظة المشغل: اللوحة تحتاج مراجعة',{exact:true}).waitFor();
  await captain.getByLabel('اللون',{exact:true}).fill('رمادي');
  await click(captain,'تحديث بيانات المركبة');
  await captain.getByText('بانتظار مراجعة المشغل',{exact:true}).waitFor();
  await click(review,'تحديث الأسطول');
  await vehicle.getByText('بانتظار المراجعة',{exact:true}).waitFor();
  await vehicle.getByRole('button').filter({hasText:/توثيق/}).click();
  await vehicle.getByText('موثقة',{exact:true}).waitFor();
  await click(captain,'تحديث الحالة');
  await captain.getByText('موثقة',{exact:true}).waitFor();
  console.log('PASS Captain vehicle revision resets rejection and Operator verification reaches the owner');

  const oversight='/operator/promotions/coupons';
  await review.route(u=>u.pathname===oversight,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
  await review.evaluate(()=>{location.hash='#/promotions';});
  await review.getByText('تعذر تحميل قائمة الكوبونات.',{exact:true}).waitFor();
  await click(review,'إعادة المحاولة');
  for(const [code,value] of [['SAVE500','5.00 YER'],['BROWSER10','10%']]){
   const row=review.getByRole('row').filter({has:review.getByText(code,{exact:true})});
   await row.getByText(value,{exact:true}).waitFor();
   await row.getByText('تمويل التاجر',{exact:true}).waitFor();
   await row.getByText('متوقف',{exact:true}).waitFor();
   assert.equal(await row.getByRole('button').count(),1);
   await row.getByRole('button',{name:'مراجعة المتجر',exact:true}).waitFor();
  }
  console.log('PASS Operator retries oversight and reads both coupon types without write controls');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(error=>{console.error(error.message);process.exitCode=1;});
