const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');

async function verify(){
 const [origin,merchant,customer,operator,storeId,itemId,control]=JSON.parse(readFileSync(0,'utf8'));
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
  await seller.getByRole('button',{name:'نظرة عامة',exact:true}).waitFor();
  assert.deepEqual(merchantReads,[],'Inactive Merchant sections must not load');
  const couponsRead=seller.waitForResponse(response=>response.request().method()==='GET'&&/\/stores\/\d+\/coupons$/.test(new URL(response.url()).pathname));
  await openMerchantSection(seller,'التسويق');
  await couponsRead;
  assert.equal(merchantReads.filter(path=>path.endsWith('/staff')).length,0,'Opening coupons must not load staff');
  await seller.getByLabel('رمز الكوبون',{exact:true}).fill('BROWSER10');
  await seller.getByLabel('عنوان العرض',{exact:true}).fill('خصم واجهة تجريبي');
  await seller.getByLabel('نسبة الخصم (%)',{exact:true}).fill('١٠');
  let previewCreates=0;
  const observeCreate=r=>{if(r.method()==='POST'&&/\/stores\/\d+\/coupons$/.test(new URL(r.url()).pathname))previewCreates++};
  seller.on('request',observeCreate);
  await click(seller,'معاينة أثر الكوبون');
  const previewResponse=seller.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname.endsWith('/coupons/preview'));
  await click(seller,'تقييم أثر الخصم');
  const evaluated=await previewResponse;
  assert.equal(evaluated.status(),200);
  const estimate=await evaluated.json();
  assert.equal(estimate.discountMinor,100);
  assert.equal(estimate.finalSubtotalMinor,900);
  assert.equal(estimate.fundingSource,'merchant');
  await seller.getByText(/تمويل المتجر · الخصم/).waitFor();
  await seller.getByLabel('إجمالي السلة التجريبية').fill('50');
  assert.equal(await seller.getByText(/تمويل المتجر · الخصم/).count(),0);
  const revisedPreview=seller.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname.endsWith('/coupons/preview'));
  await click(seller,'تقييم أثر الخصم');
  const revised=await revisedPreview;
  assert.equal(revised.request().postDataJSON().subtotalMinor,5000);
  assert.equal((await revised.json()).discountMinor,500);
  await click(seller,'إغلاق المعاينة');
  seller.off('request',observeCreate);
  assert.equal(previewCreates,0,'Draft evaluation must not create a coupon');
  await click(seller,'إنشاء الكوبون');
  await seller.getByText('تم إنشاء الكوبون BROWSER10 بنجاح.',{exact:true}).waitFor();
  await seller.getByLabel('رمز الكوبون',{exact:true}).fill('FUTURE10');
  await seller.getByLabel('عنوان العرض',{exact:true}).fill('خصم مجدول');
  await seller.getByLabel('نسبة الخصم (%)',{exact:true}).fill('10');
  await click(seller,'جدولة الكوبون اختياريًا');
  await click(seller,'البدء غدًا');
  await seller.getByLabel('تاريخ توقف الكوبون',{exact:true}).fill('1900-01-01');
  await click(seller,'إنشاء الكوبون');
  await seller.getByText('راجع تواريخ العرض. يجب أن ينتهي بعد البداية وفي وقت لاحق.',{exact:true}).waitFor();
  await click(seller,'التوقف بعد أسبوع');
  const scheduledResponse=seller.waitForResponse(r=>r.request().method()==='POST'&&/\/stores\/\d+\/coupons$/.test(new URL(r.url()).pathname));
  await click(seller,'إنشاء الكوبون');
  const scheduled=await scheduledResponse;
  assert.equal(scheduled.status(),201);
  const scheduledInput=scheduled.request().postDataJSON();
  assert.ok(Date.parse(scheduledInput.startsAt)>Date.now());
  assert.equal(Date.parse(scheduledInput.expiresAt)-Date.parse(scheduledInput.startsAt),7*86400000);
  await seller.getByText('FUTURE10',{exact:true}).locator('..').getByText('مجدول',{exact:true}).waitFor();
  const futureCard=seller.getByTestId('merchant-coupon-FUTURE10');
  await futureCard.getByRole('button',{name:'تعديل الموعد',exact:true}).click();
  const scheduleEditor=futureCard.getByTestId('coupon-schedule-editor');
  await scheduleEditor.getByLabel('تاريخ توقف الكوبون',{exact:true}).fill('2090-12-31');
  const schedulePath=/\/stores\/\d+\/coupons\/\d+\/schedule$/;
  let scheduleWrites=0,scheduleResult;
  await seller.route(schedulePath,async route=>{
   scheduleWrites++;
   const response=await route.fetch();assert.equal(response.status(),200);
   scheduleResult=await response.json();await route.abort();
  });
  await scheduleEditor.getByRole('button',{name:'مراجعة الموعد',exact:true}).click();
  await scheduleEditor.getByRole('button',{name:'تأكيد تعديل الموعد',exact:true}).click();
  await scheduleEditor.waitFor({state:'hidden'});
  assert.equal(scheduleWrites,1);
  assert.equal(Date.parse(scheduleResult.expiresAt),Date.parse('2090-12-30T21:00:00Z'));
  await seller.unroute(schedulePath);
  console.log('PASS coupon schedule correction recovers a lost response without another write');
  await seller.getByLabel('رمز الكوبون',{exact:true}).fill('LOST10');
  await seller.getByLabel('عنوان العرض',{exact:true}).fill('خصم مستعاد');
  await seller.getByLabel('نسبة الخصم (%)',{exact:true}).fill('10');
  const couponPath=/\/stores\/\d+\/coupons$/;
  let creates=0;
  await seller.route(couponPath,async route=>{
    if(route.request().method()!=='POST')return route.continue();
    creates++;
    const result=await route.fetch();
    assert.equal(result.status(),201);
    await route.abort();
  });
  await click(seller,'إنشاء الكوبون');
  await seller.getByText('وجدنا الكوبون LOST10 بالبيانات نفسها. لم نرسل طلب إنشاء آخر.',{exact:true}).waitFor();
  assert.equal(creates,1);
  await seller.unroute(couponPath);

  const buyer=await open('customer',customer,'/?account=1');
  // Keep the cart visible alongside the catalogue while testing a delayed
  // coupon response and changing quantities on the same page.
  await buyer.setViewportSize({width:1280,height:850});
  await buyer.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
  const denied=await buyer.request.post(origin+'/stores/'+storeId+'/coupons/preview',{
   headers:{Origin:origin},data:{coupon:{code:'PRIVATE',title:'خصم',discountType:'percent_bps',discountValue:1000,minSubtotalMinor:0,active:true},subtotalMinor:1000,currency:'YER'}
  });
  assert.equal(denied.status(),404,'Customer cannot evaluate a Merchant draft');
  console.log('PASS draft coupon preview is owner-only and does not create a coupon');
  let orderWrites=0;
  await buyer.route('**/orders',route=>route.request().method()==='POST'?(orderWrites++,route.abort()):route.continue());
  await coverage.finish(buyer);
  await coverage.start(buyer,'customer',origin);
  await buyer.goto(origin+'/store/'+storeId);
  await buyer.getByTestId('market-offer-'+itemId).getByRole('button',{name:/^إضافة /}).click();
  await buyer.getByLabel('رمز الكوبون',{exact:true}).fill('FUTURE10');
  await click(buyer,'تحقق من الكوبون');
  await buyer.getByText('لم يبدأ وقت استخدام هذا الكوبون بعد.',{exact:true}).waitFor();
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
  await openMerchantSection(otherTab,'التسويق');
  await otherTab.getByTestId('merchant-coupon-BROWSER10').getByRole('button',{name:'إيقاف',exact:true}).click();
  await otherTab.getByText('تم إيقاف الكوبون BROWSER10.',{exact:true}).waitFor();
  const stale=seller.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/state')&&r.request().method()==='POST');
  await seller.getByTestId('merchant-coupon-BROWSER10').getByRole('button',{name:'إيقاف',exact:true}).click();
  assert.equal((await stale).status(),409);
  await seller.getByText('تغيّرت حالة الكوبون. تم تحديث القائمة.',{exact:true}).waitFor({timeout:5000});
  await seller.getByTestId('merchant-coupon-BROWSER10').getByRole('button',{name:'إيقاف',exact:true}).waitFor({state:'hidden'});

  // Hold a response already authorized by the server, revoke its grant, and
  // reopen the section. Neither that response nor a committed command's late
  // response may restore private data after the subsequent denial.
  assert.ok(control,'Scoped Store grant fixture is required');
  const grant=async action=>assert.equal((await fetch(control+'/'+action,{method:'POST'})).status,204);
  const frame=()=>seller.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
  const deferred=()=>{let resolve;const promise=new Promise(r=>{resolve=r});return {promise,resolve}};
  const readStarted=deferred(),releaseRead=deferred(),readFinished=deferred();
  await seller.route(couponPath,async route=>{
   if(route.request().method()!=='GET')return route.continue();
   const response=await route.fetch();assert.equal(response.status(),200);
   readStarted.resolve();await releaseRead.promise;
   await route.fulfill({response});readFinished.resolve();
  },{times:1});
  await click(seller,'تحديث الكوبونات');await readStarted.promise;
  await grant('revoke');
  await openMerchantSection(seller,'الموظفون');
  const deniedRead=seller.waitForResponse(r=>r.request().method()==='GET'&&couponPath.test(new URL(r.url()).pathname)&&r.status()===404);
  await openMerchantSection(seller,'التسويق');await deniedRead;
  await seller.getByText('تعذّر تحميل كوبونات المتجر.',{exact:true}).waitFor();
  await seller.getByTestId('merchant-coupon-BROWSER10').waitFor({state:'hidden'});
  await seller.getByRole('button',{name:'إنشاء الكوبون',exact:true}).waitFor({state:'hidden'});
  releaseRead.resolve();await readFinished.promise;await frame();
  await seller.getByTestId('merchant-coupon-BROWSER10').waitFor({state:'hidden'});
  await grant('restore');await click(seller,'تحديث الكوبونات');
  await seller.getByTestId('merchant-coupon-FUTURE10').waitFor();

  const writeStarted=deferred(),releaseWrite=deferred(),writeFinished=deferred();
  let stateWrites=0;
  await seller.route(/\/stores\/\d+\/coupons\/\d+\/state$/,async route=>{
   stateWrites++;const response=await route.fetch();assert.equal(response.status(),200);
   writeStarted.resolve();await releaseWrite.promise;
   await route.fulfill({response});writeFinished.resolve();
  },{times:1});
  await seller.getByTestId('merchant-coupon-FUTURE10').getByRole('button',{name:'إيقاف',exact:true}).click();
  await writeStarted.promise;await grant('revoke');
  await openMerchantSection(seller,'الموظفون');
  const deniedAfterWrite=seller.waitForResponse(r=>r.request().method()==='GET'&&couponPath.test(new URL(r.url()).pathname)&&r.status()===404);
  await openMerchantSection(seller,'التسويق');await deniedAfterWrite;
  await seller.getByText('تعذّر تحميل كوبونات المتجر.',{exact:true}).waitFor();
  releaseWrite.resolve();await writeFinished.promise;await frame();
  await seller.getByTestId('merchant-coupon-FUTURE10').waitFor({state:'hidden'});
  assert.equal(stateWrites,1,'A delayed committed command must never be resubmitted');
  await grant('restore');await click(seller,'تحديث الكوبونات');
  await seller.getByTestId('merchant-coupon-FUTURE10').getByText('متوقف',{exact:true}).waitFor();
  let lostWrites=0;
  await seller.route(/\/stores\/\d+\/coupons\/\d+\/state$/,async route=>{
   lostWrites++;const response=await route.fetch();assert.equal(response.status(),200);await route.abort();
  },{times:1});
  await seller.getByTestId('merchant-coupon-FUTURE10').getByRole('button',{name:'تفعيل',exact:true}).click();
  await seller.getByText('تمت قراءة حالة الكوبون الحالية. لم نرسل طلب تغيير آخر.',{exact:true}).waitFor();
  assert.equal(lostWrites,1,'A lost state response must be read back without resubmission');
  const dispatchStarted=deferred(),releaseDispatch=deferred(),dispatchFinished=deferred();
  let delayedWrites=0;
  await seller.route(/\/stores\/\d+\/coupons\/\d+\/state$/,async route=>{
   delayedWrites++;dispatchStarted.resolve();await releaseDispatch.promise;
   const response=await route.fetch();assert.equal(response.status(),200);
   await route.fulfill({response});dispatchFinished.resolve();
  },{times:1});
  await seller.getByTestId('merchant-coupon-FUTURE10').getByRole('button',{name:'إيقاف',exact:true}).click();
  await dispatchStarted.promise;
  await click(seller,'الحملات');
  const reentered=seller.waitForResponse(r=>r.request().method()==='GET'&&couponPath.test(new URL(r.url()).pathname)&&r.status()===200);
  await click(seller,'العروض والكوبونات');await reentered;
  await seller.getByTestId('merchant-coupon-FUTURE10').getByRole('button',{name:'إيقاف',exact:true}).waitFor();
  releaseDispatch.resolve();await dispatchFinished.promise;
  await seller.getByTestId('merchant-coupon-FUTURE10').getByText('متوقف',{exact:true}).waitFor();
  assert.equal(delayedWrites,1,'Reopening must read back a late command without resubmitting');
  console.log('PASS revoked Store access hides stale coupon reads and committed writes; regrant reads current state');
  await click(buyer,'تحقق من الكوبون');
  await buyer.getByText('هذا الكوبون متوقف حاليًا.',{exact:true}).waitFor();
  assert.equal(orderWrites,0);

  await openMerchantSection(seller,'الموظفون');
  await seller.getByLabel('رقم الشخص (الموظف)',{exact:true}).fill('٢');
  await click(seller,'حفظ صلاحية الموظف');
  await seller.getByText(/تم حفظ صلاحية «.+» للموظف #2\./).waitFor();
  await click(seller,'سحب الصلاحية');
  await click(seller,'إلغاء');
  await seller.getByRole('button',{name:'سحب الصلاحية',exact:true}).waitFor();
  await click(seller,'سحب الصلاحية');
  await openMerchantSection(otherTab,'الموظفون');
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
  const reviewFailures=[];
  const review=await open('operator',operator,'/#/fleet',page=>page.on('response',response=>{
   if(response.status()>=400) reviewFailures.push([response.status(),new URL(response.url()).pathname]);
  }));
  const registry=review.getByTestId('operator-vehicle-registry');
  await registry.getByText('لا تملك صلاحية مراجعة هويات المركبات.',{exact:true}).waitFor();
  assert.equal(await registry.getByRole('button',{name:'مراجعة الهوية',exact:true}).count(),0,
   'A scoped registry denial must hide its actions');
  const assignment=review.getByTestId('operator-vehicle-assignment');
  await assignment.getByText('غير مصرح/غير محمّل',{exact:true}).waitFor();
  assert.equal(await assignment.getByRole('button',{name:'تفعيل بوابة التعيين',exact:true}).count(),0,
   'A scoped assignment denial must hide its actions');
  const vehicle=review.getByRole('row').filter({has:review.getByText(/FLEET77/)});
  try {
   await vehicle.getByRole('button',{name:'رفض',exact:true}).click({timeout:15000});
  } catch (error) {
   console.error('Fleet review diagnostics',reviewFailures,await review.evaluate(()=>document.body.textContent.slice(0,12000)));
   throw error;
  }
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

  const docs=captain.getByTestId('captain-vehicle-documents-panel');
  assert.equal(await docs.count(),1,'Only the active Captain route renders vehicle documents');
  await docs.getByText('التأمين',{exact:true}).click();
  await docs.getByLabel('رقم الوثيقة',{exact:true}).fill('INS-FLEET');
  await docs.getByRole('button',{name:'حفظ الوثيقة',exact:true}).click();
  await docs.getByText(/تم حفظ «التأمين»/).waitFor();
  await docs.getByText(/غير مضافة \d+ · قيد المراجعة [1-9]/).waitFor();
  await click(review,'تحديث الوثائق');
  const insurance=review.getByRole('row').filter({has:review.getByText('INS-FLEET',{exact:true})});
  await insurance.getByText('FLEET77',{exact:true}).waitFor();
  await insurance.getByRole('button',{name:'اعتماد',exact:true}).click();
  await insurance.getByText('موثقة',{exact:true}).waitFor();
  await insurance.getByRole('button',{name:'رفض',exact:true}).click();
  const documentDialog=review.getByRole('dialog');
  await documentDialog.getByPlaceholder(/سبب/).fill('مراجعة قديمة');
  await captain.getByLabel('رقم اللوحة',{exact:true}).fill('FLEET88');
  const refreshedDocs=captain.waitForResponse(r=>new URL(r.url()).pathname==='/captain/vehicle/documents'&&r.request().method()==='GET');
  await click(captain,'تحديث بيانات المركبة');
  assert.equal((await refreshedDocs).status(),200);
  await docs.getByText(/التأمين.*قيد المراجعة/).waitFor();
  await docs.getByText(/التأمين.*قيد المراجعة/).click();
  await docs.getByText('النسخة #3',{exact:true}).waitFor();
  await documentDialog.getByRole('button',{name:'تأكيد الرفض',exact:true}).click();
  await review.getByText('تغيّرت بيانات الوثيقة. تم تحديث القائمة.',{exact:true}).waitFor();
  await insurance.getByText('بانتظار المراجعة',{exact:true}).waitFor();
  await insurance.getByText('FLEET88',{exact:true}).waitFor();
  console.log('PASS Vehicle change refreshes Captain documents and rejects stale Operator review');

  const inspections=captain.getByTestId('captain-vehicle-inspections');
  await inspections.getByRole('button',{name:'توجد ملاحظات',exact:true}).click();
  await inspections.getByLabel('ملاحظات الفحص',{exact:true}).fill('صوت عند الفرملة');
  const inspectionRequests=[];
  captain.on('request',request=>{
   if(new URL(request.url()).pathname==='/captain/vehicle/inspections'&&request.method()==='POST')
    inspectionRequests.push(request.postDataJSON().requestId);
  });
  const inspectionRoute=async route=>{
   if(route.request().method()!=='POST')return route.continue();
   const response=await route.fetch();
   assert.equal(response.status(),200);
   await route.abort('failed');
  };
  await captain.route('**/captain/vehicle/inspections',inspectionRoute);
  await inspections.getByRole('button',{name:'تسجيل تقرير الفحص',exact:true}).click();
  await inspections.getByRole('button',{name:'إعادة إرسال التقرير',exact:true}).waitFor();
  await captain.unroute('**/captain/vehicle/inspections',inspectionRoute);
  await coverage.checkpoint(captain);await captain.reload();
  await inspections.getByRole('button',{name:'إعادة إرسال التقرير',exact:true}).click();
  await inspections.getByText(/تم تسجيل تقرير الفحص\./).waitFor();
  assert.equal(inspectionRequests.length,2);
  assert.equal(inspectionRequests[0],inspectionRequests[1]);
  await click(review,'عرض التقارير');
  await review.getByText('صوت عند الفرملة',{exact:true}).waitFor();
  await captain.evaluate(()=>sessionStorage.setItem('bthwani.captain-inspection.3.v1','{'));
  await coverage.checkpoint(captain);await captain.reload();
  await inspections.getByText('تعذر استعادة الطلب المعلق.',{exact:true}).waitFor();
  await inspections.getByText('صوت عند الفرملة',{exact:true}).waitFor();
  await inspections.getByRole('button',{name:'مسح المسودة التالفة',exact:true}).click();
  await inspections.getByRole('button',{name:'تأكيد مسح المسودة التالفة',exact:true}).click();
  await inspections.getByRole('button',{name:'تسجيل تقرير الفحص',exact:true}).waitFor();
  console.log('PASS Inspection survives an unknown response and reload with one original report');
  const failHistory=route=>route.fulfill({status:503,json:{error:'unavailable'}});
  await captain.route(u=>u.pathname==='/captain/vehicle/inspections'&&u.searchParams.has('before'),failHistory,{times:1});
  await inspections.getByRole('button',{name:'تحميل تقارير أقدم',exact:true}).click();
  await inspections.getByText('تعذر تحميل التقارير الأقدم. أعد المحاولة.',{exact:true}).waitFor();
  await inspections.getByText('صوت عند الفرملة',{exact:true}).waitFor();
  await inspections.getByRole('button',{name:'تحميل تقارير أقدم',exact:true}).click();
  await inspections.getByText('تقرير تاريخي 55',{exact:true}).waitFor();
  await inspections.getByRole('button',{name:'تحميل تقارير أقدم',exact:true}).click();
  await inspections.getByText('تقرير تاريخي 1',{exact:true}).waitFor();
  await review.getByRole('button',{name:'تحميل تقارير أقدم',exact:true}).click();
  await review.locator('.ant-pagination-item-11').click();
  await review.getByText('تقرير تاريخي 1',{exact:true}).waitFor();
  console.log('PASS Captain and Operator load older inspection reports');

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
