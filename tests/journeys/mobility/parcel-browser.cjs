const assert=require('node:assert/strict');
const {expect}=require('playwright/test');
const {verifyDirections}=require('./directions.cjs');
const {verifyHistoryPage}=require('./history-page.cjs');
const {readFileSync}=require('node:fs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openCustomerService}=require('../_shared/customer-services.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openOperatorMenu,revealOperatorGroup}=require('../_shared/operator-navigation.cjs');
const {navigationGroups}=require('../../../apps/operator/src/ui/navigation-groups.ts');

async function verify(){
 const [origin,customer,operator,area]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 const open=async(role,credentials,route)=>{
  const page=await browser.newPage({viewport:{width:role==='operator'?1280:390,height:850}});
  await serveFixtureRole(page,origin,role);
  await coverage.start(page,role,origin);
  await page.goto(origin+route);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  return page;
 };
 try {
  const buyer=await open('customer',customer,'/?account=1');
  await buyer.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
  assert.equal(await buyer.getByRole('button',{name:'طلبات الخدمات المؤسسية',exact:true}).count(),0);
  await openCustomerService(buyer,'وصل لي');
  const firstPin=buyer.getByRole('button',{name:/^استخدام عنوان محفوظ للاستلام — عنوان متطابق.*15\.2, 44\.2$/});
  const secondPin=buyer.getByRole('button',{name:/^استخدام عنوان محفوظ للاستلام — عنوان متطابق.*15\.3, 44\.2$/});
  await firstPin.click();
  await buyer.getByLabel('تفاصيل الوصول للاستلام (اختياري)',{exact:true}).fill('بوابة أولى');
  await buyer.getByLabel('تفاصيل الوصول للتسليم (اختياري)',{exact:true}).fill('بوابة التسليم');
  await secondPin.click();
  await expect(buyer.getByLabel('تفاصيل الوصول للاستلام (اختياري)',{exact:true})).toHaveValue('');
  await expect(buyer.getByLabel('تفاصيل الوصول للتسليم (اختياري)',{exact:true})).toHaveValue('بوابة التسليم');
  await buyer.getByLabel('تفاصيل الوصول للتسليم (اختياري)',{exact:true}).fill('');
  assert.equal(await firstPin.getAttribute('aria-pressed'),'false');
  assert.equal(await secondPin.getAttribute('aria-pressed'),'true');
  await expect(buyer.getByLabel('خط عرض الاستلام',{exact:true})).toHaveValue('15.3');
  for (const [label,field] of [['استخدام عنوان محفوظ للاستلام','عنوان الاستلام'],['استخدام عنوان محفوظ للتسليم','عنوان التسليم']]) {
   await buyer.getByRole('button',{name:new RegExp(`^${label} — عنوان اختبار المسار.*شارع محفوظ للاختبار$`)}).click();
   await expect(buyer.getByLabel(field,{exact:true})).toHaveValue('شارع محفوظ للاختبار');
   const endpoint=field==='عنوان الاستلام'?'الاستلام':'التسليم';
   await expect(buyer.getByLabel('خط عرض '+endpoint,{exact:true})).toHaveValue('15.1234567');
   await expect(buyer.getByLabel('خط طول '+endpoint,{exact:true})).toHaveValue('44.1234567');
   await buyer.getByLabel(field,{exact:true}).fill('');
  }
  await buyer.getByLabel('خط عرض الاستلام',{exact:true}).fill('15.3');
  await buyer.getByLabel('خط طول الاستلام',{exact:true}).fill('44.2');
  await buyer.getByLabel('خط عرض التسليم',{exact:true}).fill('15.4');
  await buyer.getByLabel('خط طول التسليم',{exact:true}).fill('44.3');
  await buyer.getByLabel('عنوان الاستلام',{exact:true}).fill('عنوان استلام جديد');
  await expect(buyer.getByLabel('خط عرض الاستلام',{exact:true})).toHaveValue('');
  await expect(buyer.getByLabel('خط طول الاستلام',{exact:true})).toHaveValue('');
  await expect(buyer.getByLabel('خط عرض التسليم',{exact:true})).toHaveValue('15.4');
  await buyer.getByRole('button',{name:/^استخدام عنوان محفوظ للتسليم — عنوان اختبار المسار.*شارع محفوظ آخر$/}).click();
  await expect(buyer.getByLabel('خط عرض التسليم',{exact:true})).toHaveValue('');
  await expect(buyer.getByLabel('خط طول التسليم',{exact:true})).toHaveValue('');
  await buyer.getByRole('button',{name:/^استخدام عنوان محفوظ للتسليم — عنوان اختبار المسار.*شارع محفوظ للاختبار$/}).click();
  console.log('PASS Parcel location changes clear only their own coordinates');
  await expect(buyer.getByLabel('اسم المستلم',{exact:true})).toHaveValue('مستلم محفوظ');
  await buyer.getByLabel('اسم المستلم',{exact:true}).fill('');
  console.log('PASS Parcel saved address fills destination recipient only on selection');
  const endpoint='/logistics/parcels';
  const areas=buyer.getByRole('button',{name:area,exact:true});
  await areas.nth(0).click();
  await areas.nth(1).click();
  for(const [label,value] of [['عنوان الاستلام','شارع استلام اختبار'],['عنوان التسليم','شارع تسليم اختبار'],
   ['اسم المستلم','مستلم تجريبي'],['وصف الغرض','طرد واجهة اختبار']]) await buyer.getByLabel(label,{exact:true}).fill(value);
  const sendParcel=buyer.getByRole('button',{name:'إرسال طلب وصل لي',exact:true});
  assert.ok(await sendParcel.isDisabled(),'Both endpoint pins are required before submission');
  await buyer.getByLabel('خط عرض الاستلام',{exact:true}).fill('15.3');
  assert.ok(await sendParcel.isDisabled(),'A partial pickup pin cannot be submitted');
  await buyer.getByLabel('خط طول الاستلام',{exact:true}).fill('44.2');
  assert.ok(await sendParcel.isDisabled(),'Changing the drop-off address clears its saved pin');
  await buyer.getByLabel('خط عرض التسليم',{exact:true}).fill('15.4');
  assert.ok(await sendParcel.isDisabled(),'A partial drop-off pin cannot be submitted');
  await buyer.getByLabel('خط طول التسليم',{exact:true}).fill('44.3');
  await buyer.getByLabel('تفاصيل الوصول للاستلام (اختياري)',{exact:true}).fill('بوابة الاستلام');
  const swap=buyer.getByRole('button',{name:'تبديل الاستلام والتسليم',exact:true});
  await swap.click();
  await expect(buyer.getByLabel('عنوان الاستلام',{exact:true})).toHaveValue('شارع تسليم اختبار');
  await expect(buyer.getByLabel('خط عرض الاستلام',{exact:true})).toHaveValue('15.4');
  await expect(buyer.getByLabel('تفاصيل الوصول للتسليم (اختياري)',{exact:true})).toHaveValue('بوابة الاستلام');
  await expect(buyer.getByLabel('اسم المستلم',{exact:true})).toHaveValue('');
  await swap.click();
  await buyer.getByLabel('اسم المستلم',{exact:true}).fill('مستلم تجريبي');
  await buyer.getByLabel('تفاصيل الوصول للاستلام (اختياري)',{exact:true}).fill('');
  assert.ok(await sendParcel.isEnabled(),'Both complete pins enable submission');
  const attempts=[];
  let committed;
  await buyer.route(u=>u.pathname===endpoint,async route=>{
   const request=route.request();
   if(request.method()!=='POST')return route.continue();
   attempts.push(request.postDataJSON());
   if(attempts.length!==1)return route.continue();
   const original=await route.fetch();
   assert.equal(original.status(),201);
   committed=await original.json();
   await route.abort();
  });
  await buyer.getByRole('button',{name:'إرسال طلب وصل لي',exact:true}).click();
  await buyer.getByText('لم يتأكد إرسال طلب وصل لي. يمكنك إعادة محاولة الطلب نفسه دون تكراره.',{exact:true}).waitFor();
  assert.ok(committed?.id);
  assert.match(attempts[0].requestId,/^[0-9a-f-]{36}$/);
  assert.deepEqual(
   [attempts[0].pickupLatitude,attempts[0].pickupLongitude,attempts[0].dropoffLatitude,attempts[0].dropoffLongitude],
   [15.3,44.2,15.4,44.3]
  );
  assert.equal(await buyer.getByLabel('وصف الغرض',{exact:true}).isEditable(),false);

  await buyer.getByRole('button',{name:'تحديث',exact:true}).click();
  await buyer.getByText('طلب وصل لي #'+committed.id,{exact:true}).waitFor();
  assert.equal(attempts.length,1,'Reading the stored parcel must not replay the write');
  const key=attempts[0].requestId;
  const saved=await buyer.evaluate(()=>Object.entries(localStorage).filter(([name])=>name.startsWith('bthwani.parcel.v1.')));
  assert.equal(saved.length,1);
  assert.ok(saved[0][0].endsWith(key));
  assert.equal(saved[0][1],'1','Only the opaque request ID is stored, not parcel details');
  await coverage.finish(buyer);
  await coverage.start(buyer,'customer',origin);
  await buyer.route(u=>u.pathname==='/logistics/parcels/submissions/'+key,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
  await buyer.reload();
  await buyer.getByText('تعذّر التحقق من الطلب المحفوظ. أعد قراءة حالته دون إعادة إرساله.',{exact:true}).waitFor();
  const retrieved=buyer.waitForResponse(r=>new URL(r.url()).pathname==='/logistics/parcels/submissions/'+key&&r.status()===200);
  await buyer.getByRole('button',{name:'تحقّق من حالة الطلب المحفوظ',exact:true}).click();
  const {id}=await (await retrieved).json();
  assert.equal(id,committed.id);
  await buyer.getByText(`تم تأكيد طلب وصل لي #${id}.`,{exact:true}).waitFor();
  assert.equal(attempts.length,1,'Reload and recovery must not replay the POST');
  assert.equal(await buyer.getByText('طرد واجهة اختبار',{exact:true}).count(),1);
  assert.equal(await buyer.evaluate(()=>Object.keys(localStorage).filter(name=>name.startsWith('bthwani.parcel.v1.')).length),0);
  console.log('PASS parcel checkpoint is recovered by readback after reloading without another write');
  const op=await open('operator',operator,'/#/logistics');
  const menu=await openOperatorMenu(op);
  await revealOperatorGroup(menu,navigationGroups.find(group=>group.key==='operations'));
  assert.equal(await menu.getByRole('menuitem',{name:'طلبات الخدمات',exact:true}).count(),0);
  const row=op.getByRole('row').filter({has:op.getByText('طرد واجهة اختبار',{exact:true})});
  await row.getByRole('button',{name:'تسعير / تحديث',exact:true}).click();
  const dialog=op.getByRole('dialog');
  await dialog.getByRole('button',{name:'حفظ التحديث',exact:true}).click();
  await op.getByText('أدخل قيمة عرض سعر صالحة.',{exact:true}).waitFor();
  await dialog.getByPlaceholder('قيمة عرض السعر بالوحدة الصغرى (إلزامي عند التسعير)').fill('١٧٥٠');
  await dialog.getByPlaceholder('ملاحظة تشغيلية للعميل').fill('تسعير تجريبي');
  const deadline=new Date(Date.now()+3*3600000+3600000).toISOString().slice(0,16);
  await dialog.getByLabel('انتهاء العرض اختياريًا بتوقيت اليمن',{exact:true}).fill(deadline);
  const quote=op.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/'+id+'/status')&&r.request().method()==='POST');
  await dialog.getByRole('button',{name:'حفظ التحديث',exact:true}).click();
  const quoted=await quote;
  assert.equal(quoted.status(),200);
  assert.ok((await quoted.json()).quoteExpiresAt);
  await row.getByText('تم التسعير',{exact:true}).waitFor();
  const stale=buyer.waitForResponse(r=>new URL(r.url()).pathname===endpoint+'/'+id+'/cancel'&&r.request().method()==='POST');
  const card=buyer.getByTestId('customer-parcels-panel');
  await card.getByRole('button',{name:'إلغاء الطلب',exact:true}).click();
  assert.equal((await stale).status(),409);
  await buyer.getByText('تغيّرت حالة الطلب. تم تحديث القائمة.',{exact:true}).waitFor({timeout:5000});
  await buyer.getByText('عرض السعر: 17.50 YER',{exact:true}).waitFor();
  await buyer.getByText(/ينتهي العرض/).waitFor();
  await buyer.getByText('ملاحظة: تسعير تجريبي',{exact:true}).waitFor();
  // The UI must stop offering approval after the displayed deadline.
  const expiredBuyer=await open('customer',customer,'/?account=1');
  await expiredBuyer.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
  await openCustomerService(expiredBuyer,'وصل لي');
  await expiredBuyer.getByText('طلب وصل لي #'+id,{exact:true}).waitFor();
  await expiredBuyer.clock.setFixedTime(new Date(Date.now()+2*3600000));
  await expiredBuyer.reload();
  const expiredCard=expiredBuyer.getByText('طلب وصل لي #'+id,{exact:true}).locator('..').locator('..');
  await expiredCard.getByText('انتهى عرض السعر. انتظر تحديثه من المشغل.',{exact:true}).waitFor();
  assert.equal(await expiredCard.getByRole('button',{name:'مراجعة عرض السعر',exact:true}).count(),0);
  await coverage.finish(expiredBuyer);
  await expiredBuyer.close();
  console.log('PASS Expired parcel quote cannot be approved in Customer');
  await row.getByRole('button',{name:'تسعير / تحديث',exact:true}).click();
  let cancellationWrites=0;
  const cancelPath='**'+endpoint+'/'+id+'/cancel';
  await buyer.route(cancelPath,async route=>{
   cancellationWrites++;
   const response=await route.fetch();
   assert.equal(response.status(),200);
   await route.abort('failed');
  });
  await card.getByRole('button',{name:'إلغاء الطلب',exact:true}).click();
  await buyer.getByText('تم إلغاء طلب وصل لي #'+id+'.',{exact:true}).waitFor();
  assert.equal(cancellationWrites,1);
  await buyer.unroute(cancelPath);
  const staleUpdate=op.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/'+id+'/status')&&r.request().method()==='POST');
  await dialog.getByRole('button',{name:'حفظ التحديث',exact:true}).click();
  assert.equal((await staleUpdate).status(),409);
  await op.getByText('تغيّرت بيانات الغرض أو لم تعد إحدى منطقتي الخدمة متاحة للتسعير. تم تحديث القائمة.',{exact:true}).waitFor();
  await dialog.waitFor({state:'hidden'});
  await row.getByText('ملغي',{exact:true}).waitFor();
  assert.ok(await row.getByRole('button',{name:'تسعير / تحديث',exact:true}).isDisabled());
  console.log('PASS Parcel browser request, quote validation and Customer cancellation verified by Operator readback');
  for(const [label,value] of [['عنوان الاستلام','شارع استلام اختبار'],['عنوان التسليم','شارع تسليم اختبار'],
   ['اسم المستلم','مستلم تجريبي'],['وصف الغرض','طرد حيازة اختبار']]) await buyer.getByLabel(label,{exact:true}).fill(value);
  for(const [label,value] of [['خط عرض الاستلام','15.35'],['خط طول الاستلام','44.2'],
   ['خط عرض التسليم','15.36'],['خط طول التسليم','44.21']]) await buyer.getByLabel(label,{exact:true}).fill(value);
  const created=buyer.waitForResponse(r=>new URL(r.url()).pathname===endpoint&&r.request().method()==='POST');
  await buyer.getByRole('button',{name:'إرسال طلب وصل لي',exact:true}).click();
  const second=await (await created).json();
  await buyer.getByText('تم تأكيد طلب وصل لي #'+second.id+'.',{exact:true}).waitFor();
  await op.getByRole('button',{name:'تحديث الطلبات',exact:true}).click();
  const assignedRow=op.getByRole('row').filter({has:op.getByText('طرد حيازة اختبار',{exact:true})});
  await assignedRow.getByRole('button',{name:'تسعير / تحديث',exact:true}).click();
  await buyer.route('**/logistics/parcels/history*',route=>route.request().method()==='GET'
   ?route.fulfill({status:503,json:{error:'unavailable'}}):route.continue(),{times:1});
  const quoteDialog=op.getByRole('dialog');
  await quoteDialog.getByPlaceholder('قيمة عرض السعر بالوحدة الصغرى (إلزامي عند التسعير)').fill('2000');
  await quoteDialog.getByRole('button',{name:'حفظ التحديث',exact:true}).click();
  await assignedRow.getByText('تم التسعير',{exact:true}).waitFor();
  const customerCard=buyer.getByText('طلب وصل لي #'+second.id,{exact:true}).locator('..').locator('..');
  await buyer.getByText('تعذّر تحديث حالة طلبات وصل لي. أعد المحاولة أو انتظر التحديث التلقائي.',{exact:true}).waitFor({timeout:30000});
  await customerCard.getByText('تم التسعير',{exact:true}).waitFor({timeout:30000});
  assert.equal(await buyer.getByText('تعذّر تحديث حالة طلبات وصل لي. أعد المحاولة أو انتظر التحديث التلقائي.',{exact:true}).count(),0);
  console.log('PASS Customer parcel quote updates automatically');
  await buyer.route('**/logistics/parcels/history*',route=>route.request().method()==='GET'
   ?route.fulfill({status:403,json:{error:'forbidden'}}):route.continue(),{times:1});
  await buyer.getByText('انتهت صلاحية الوصول إلى سجل طلبات وصل لي. تحقّق من حسابك وأعد تحميل السجل.',{exact:true}).waitFor({timeout:30000});
  assert.equal(await customerCard.count(),0);
  await buyer.getByRole('button',{name:'إعادة تحميل سجل طلبات وصل لي',exact:true}).click();
  await customerCard.getByText('تم التسعير',{exact:true}).waitFor();
  console.log('PASS Denied parcel tracking clears private history until reloaded');
  // Hold the old read while the Operator changes the quote.
  const historyPath='**/logistics/parcels/history*';
  let oldHistory, captureHistory;
  const historyCaptured=new Promise(resolve=>{captureHistory=resolve});
  await buyer.route(historyPath,async route=>{
   if(route.request().method()!=='GET')return route.continue();
   if(!oldHistory){
    const response=await route.fetch();
    oldHistory=await response.json();
    captureHistory();
   }
   await route.fulfill({status:200,json:oldHistory});
  });
  await buyer.getByRole('button',{name:'تحديث',exact:true}).click();
  await historyCaptured;
  await customerCard.getByText('عرض السعر: 20.00 YER',{exact:true}).waitFor();
  assert.ok(oldHistory?.active.some(item=>item.id===second.id));
  await customerCard.getByRole('button',{name:'مراجعة عرض السعر',exact:true}).click();
  await assignedRow.getByRole('button',{name:'تسعير / تحديث',exact:true}).click();
  await quoteDialog.getByPlaceholder('قيمة عرض السعر بالوحدة الصغرى (إلزامي عند التسعير)').fill('2500');
  await quoteDialog.getByRole('button',{name:'حفظ التحديث',exact:true}).click();
  await assignedRow.getByText('25.00 YER',{exact:true}).waitFor();
  const approvalPath='**/logistics/parcels/'+second.id+'/approve-quote';
  await buyer.unroute(historyPath);
  const staleApproval=buyer.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/'+second.id+'/approve-quote'));
  await customerCard.getByRole('button',{name:'تأكيد الموافقة على السعر',exact:true}).click();
  assert.equal((await staleApproval).status(),409);
  await buyer.getByText('تغيّر العرض أو لم تعد الخدمة متاحة. راجع حالة الطلب قبل الموافقة.',{exact:true}).waitFor();
  await customerCard.getByText('عرض السعر: 25.00 YER',{exact:true}).waitFor();
  let approvals=0;
  await buyer.route(approvalPath,async route=>{
   approvals++;
   const response=await route.fetch();
   assert.equal(response.status(),200);
   await route.abort('failed');
  });
  await customerCard.getByRole('button',{name:'مراجعة عرض السعر',exact:true}).click();
  await customerCard.getByRole('button',{name:'تأكيد الموافقة على السعر',exact:true}).click();
  await customerCard.getByText('تمت الموافقة على السعر، بانتظار الكابتن.',{exact:true}).waitFor();
  assert.equal(approvals,1,'A committed approval must recover by reading, without another write');
  await buyer.unroute(approvalPath);
  console.log('PASS Changed parcel quote requires a new review and lost approval recovers by readback');
  const captain=await open('captain',operator,'/?page=parcels');
  const panel=captain.getByTestId('captain-parcel-'+second.id);
  await panel.getByText('طلب وصل لي #'+second.id,{exact:true}).waitFor();
  assert.equal(await panel.getByText('المستلم: مستلم تجريبي',{exact:true}).count(),0);
  assert.equal(await panel.getByText('من: شارع استلام اختبار',{exact:true}).count(),0);
  assert.equal(await panel.getByRole('button',{name:'الاتجاهات إلى نقطة الاستلام',exact:true}).count(),0);
  for(const action of ['قبول الطرد','تأكيد الاستلام']){
   if(action==='تأكيد الاستلام') await verifyDirections(captain,panel,'الاتجاهات إلى نقطة الاستلام','15.35,44.2');
   const control=panel.getByRole('button',{name:action,exact:true});
   await control.click();
   await captain.getByText('تم تحديث حالة طلب وصل لي #'+second.id,{exact:false}).waitFor();
   if(action==='قبول الطرد'){
    await panel.getByText('من: شارع استلام اختبار',{exact:true}).waitFor();
    await op.getByRole('button',{name:'تحديث الطلبات',exact:true}).click();
    await assignedRow.getByText('مقبول',{exact:true}).waitFor();
    assert.ok(await assignedRow.getByRole('button',{name:'تسعير / تحديث',exact:true}).isDisabled());
   }
  }
  await verifyDirections(captain,panel,'الاتجاهات إلى نقطة التسليم','15.36,44.21');
  await panel.getByRole('button',{name:'تعذّر التسليم',exact:true}).click();
  await panel.getByRole('button',{name:'المستلم غير متاح',exact:true}).click();
  await panel.getByLabel('ملاحظة (اختيارية)',{exact:true}).fill('لم يرد المستلم');
  await panel.getByRole('button',{name:'تسجيل تعذّر التسليم',exact:true}).click();
  await captain.getByText('تم تسجيل تعذّر التسليم لطلب وصل لي #'+second.id+'.',{exact:true}).waitFor({timeout:30000});
  await panel.getByText('تعذّر التسليم',{exact:true}).waitFor();
  await buyer.getByRole('button',{name:'تحديث',exact:true}).click();
  await customerCard.getByText('تعذّر التسليم (1): المستلم غير متاح — لم يرد المستلم',{exact:true}).waitFor({timeout:30000});
  await op.getByRole('button',{name:'تحديث الطلبات',exact:true}).click();
  const opExcRow=op.locator('tr').filter({hasText:'#'+second.id});
  await opExcRow.getByText('المستلم غير متاح (1) — لم يرد المستلم',{exact:true}).waitFor({timeout:30000});
  await opExcRow.getByRole('button',{name:'إغلاق التعذّر',exact:true}).click();
  const resolveModal=op.getByRole('dialog');
  await resolveModal.getByText('سبب التعذّر: المستلم غير متاح (محاولة 1)',{exact:true}).waitFor({timeout:30000});
  await resolveModal.getByText('لم يرد المستلم',{exact:true}).waitFor({timeout:30000});
  await resolveModal.getByRole('button',{name:'إلغاء',exact:true}).click();
  await panel.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
  await captain.getByText('تم تحديث حالة طلب وصل لي #'+second.id+' إلى «قيد التوصيل».',{exact:true}).waitFor({timeout:30000});
  console.log('PASS Captain records failed delivery exception and retries with rotated handoff code');
  await panel.getByRole('button',{name:'عرض رمز التسليم',exact:true}).click();
  const proof=await panel.getByText(/^[0-9a-f]{8}$/).innerText();
  await customerCard.getByLabel('رمز تسليم الغرض',{exact:true}).fill(proof,{timeout:30000});
  let confirmations=0;
  const confirmPath='**/logistics/parcels/'+second.id+'/confirm-delivery';
  await buyer.route(confirmPath,async route=>{
   confirmations++;
   const response=await route.fetch();
   assert.equal(response.status(),200);
   await route.abort('failed');
  });
  await customerCard.getByRole('button',{name:'تأكيد استلام الغرض',exact:true}).click();
  await customerCard.getByText('تم التسليم',{exact:true}).waitFor({timeout:30000});
  assert.equal(confirmations,1,'Lost delivery response must recover without another confirmation');
  await buyer.unroute(confirmPath);
  await panel.getByText('تم التسليم',{exact:true}).waitFor({timeout:30000});
  console.log('PASS Parcel delivery requires Customer proof and recovers a lost confirmation response');
  await customerCard.getByText('تم التسليم',{exact:true}).waitFor({timeout:30000});
  const parcelSearch=buyer.getByLabel('البحث برقم الطلب في السجل',{exact:true});
  await parcelSearch.fill('999999999');
  await buyer.getByText('لا توجد طرود سابقة مطابقة للبحث.',{exact:true}).waitFor();
  assert.equal(await customerCard.count(),0);
  await parcelSearch.fill(String(second.id).replace(/[0-9]/g,n=>String.fromCharCode(0x660+Number(n))));
  await customerCard.getByText('تم التسليم',{exact:true}).waitFor();
  await buyer.getByRole('button',{name:'مسح البحث',exact:true}).click();
  await expect(parcelSearch).toHaveValue('');
  await verifyHistoryPage(buyer,{endpoint:'/logistics/parcels',id:second.id,label:'طلب وصل لي',
    more:'عرض طرود سابقة إضافية',refresh:'تحديث',search:'البحث برقم الطلب في السجل',
    denied:'انتهت صلاحية الوصول إلى سجل طلبات وصل لي.',reload:'إعادة تحميل سجل طلبات وصل لي'});
  console.log('PASS Customer parcel delivery updates automatically');
  await buyer.route('**/logistics/parcels/history*',route=>route.request().method()==='GET'
   ?route.fulfill({status:403,json:{error:'forbidden'}}):route.continue(),{times:1});
  await buyer.getByRole('button',{name:'تحديث',exact:true}).click();
  await buyer.getByText('تعذّر تحميل طلبات وصل لي.',{exact:true}).waitFor();
  assert.equal(await customerCard.count(),0);
  await buyer.getByRole('button',{name:'إعادة تحميل سجل طلبات وصل لي',exact:true}).click();
  await customerCard.getByText('تم التسليم',{exact:true}).waitFor();
  console.log('PASS Denied parcel refresh clears private history until reloaded');

  // Verify structured payload attributes, independent access details/pins + Operator exception resolution (409 conflict + returned closure across all 3 roles).
  for(const [label,value] of [['عنوان الاستلام','شارع استلام إرجاع'],['تفاصيل الوصول للاستلام (اختياري)','البوابة الشمالية - الدور 2'],
   ['خط عرض الاستلام','١٥٫٣٥٤٧'],['خط طول الاستلام','٤٤٫٢٠٦٦'],
   ['عنوان التسليم','شارع تسليم إرجاع'],['تفاصيل الوصول للتسليم (اختياري)','مقابل الصيدلية - شقة 4'],
   ['خط عرض التسليم','15.3694'],['خط طول التسليم','44.1910'],
   ['اسم المستلم','مستلم إرجاع'],['وصف الغرض','طرد إرجاع اختبار']]) await buyer.getByLabel(label,{exact:true}).fill(value);
  await buyer.getByRole('button',{name:'إلكترونيات',exact:true}).click();
  await buyer.getByRole('button',{name:'متوسط',exact:true}).click();
  await buyer.getByLabel('الوزن بالكيلوجرام (اختياري)',{exact:true}).fill('٢٫٥٠١');
  await buyer.getByRole('button',{name:'قابل للكسر',exact:true}).click();
  const retCreated=buyer.waitForResponse(r=>new URL(r.url()).pathname===endpoint&&r.request().method()==='POST');
  await buyer.getByRole('button',{name:'إرسال طلب وصل لي',exact:true}).click();
  const retResp=await retCreated;
  const retText=await retResp.text();
  assert.equal(retResp.status(),201,`Expected 201 creating parcel, got ${retResp.status()}: ${retText} (sent ${retResp.request().postData()})`);
  const retParcel=JSON.parse(retText);
  assert.ok(retParcel?.id);
  assert.equal(retParcel.itemType,'electronics');
  assert.equal(retParcel.sizeClass,'medium');
  assert.equal(retParcel.weightGrams,2501);
  assert.equal(retParcel.fragile,true);
  assert.equal(retParcel.pickupAccessNote,'البوابة الشمالية - الدور 2');
  assert.equal(retParcel.pickupLatitude,15.3547);
  assert.equal(retParcel.pickupLongitude,44.2066);
  assert.equal(retParcel.dropoffAccessNote,'مقابل الصيدلية - شقة 4');
  assert.equal(retParcel.dropoffLatitude,15.3694);
  assert.equal(retParcel.dropoffLongitude,44.191);
  await buyer.getByText('تم تأكيد طلب وصل لي #'+retParcel.id+'.',{exact:true}).waitFor();

  await op.getByRole('button',{name:'تحديث الطلبات',exact:true}).click();
  const retOpRow=op.getByRole('row').filter({has:op.getByText('طرد إرجاع اختبار',{exact:true})});
  await retOpRow.getByText('إلكترونيات',{exact:true}).waitFor();
  await retOpRow.getByText('متوسط',{exact:true}).waitFor();
  await retOpRow.getByText('2.501 كجم',{exact:true}).waitFor();
  await retOpRow.getByText('قابل للكسر',{exact:true}).waitFor();
  await retOpRow.getByText('وصول الاستلام: البوابة الشمالية - الدور 2',{exact:true}).waitFor();
  await retOpRow.getByText('دبوس الاستلام: 15.35470, 44.20660',{exact:true}).waitFor();
  await retOpRow.getByText('وصول التسليم: مقابل الصيدلية - شقة 4',{exact:true}).waitFor();
  await retOpRow.getByText('دبوس التسليم: 15.36940, 44.19100',{exact:true}).waitFor();
  await retOpRow.getByRole('button',{name:'تسعير / تحديث',exact:true}).click();
  const retQuoteDialog=op.getByRole('dialog');
  await retQuoteDialog.getByPlaceholder('قيمة عرض السعر بالوحدة الصغرى (إلزامي عند التسعير)').fill('1500');
  await retQuoteDialog.getByRole('button',{name:'حفظ التحديث',exact:true}).click();
  await retOpRow.getByText('تم التسعير',{exact:true}).waitFor();

  await buyer.getByRole('button',{name:'تحديث',exact:true}).click();
  const retCustCard=buyer.getByText('طلب وصل لي #'+retParcel.id,{exact:true}).locator('..').locator('..');
  await retCustCard.getByText('إلكترونيات',{exact:true}).waitFor();
  await retCustCard.getByText('2.501 كجم',{exact:true}).waitFor();
  await retCustCard.getByRole('button',{name:'مراجعة عرض السعر',exact:true}).click();
  await retCustCard.getByRole('button',{name:'تأكيد الموافقة على السعر',exact:true}).click();
  await retCustCard.getByText('تمت الموافقة على السعر، بانتظار الكابتن.',{exact:true}).waitFor();

  const retCapPanel=captain.getByTestId('captain-parcel-'+retParcel.id);
  await retCapPanel.getByText('طلب وصل لي #'+retParcel.id,{exact:true}).waitFor({timeout:30000});
  await retCapPanel.getByText('إلكترونيات',{exact:true}).waitFor();
  await retCapPanel.getByText('متوسط',{exact:true}).waitFor();
  await retCapPanel.getByText('2.501 كجم',{exact:true}).waitFor();
  await retCapPanel.getByText('قابل للكسر',{exact:true}).waitFor();
  assert.equal(await retCapPanel.getByText('المستلم: مستلم إرجاع',{exact:true}).count(),0);
  assert.equal(await retCapPanel.getByText('الوصف: طرد إرجاع اختبار',{exact:true}).count(),0);
  assert.equal(await retCapPanel.getByText('تفاصيل الاستلام: البوابة الشمالية - الدور 2',{exact:true}).count(),0);
  assert.equal(await retCapPanel.getByText('تفاصيل التسليم: مقابل الصيدلية - شقة 4',{exact:true}).count(),0);
  assert.equal(await retCapPanel.getByText('إحداثيات الاستلام: 15.35470, 44.20660',{exact:true}).count(),0);
  assert.equal(await retCapPanel.getByText('إحداثيات التسليم: 15.36940, 44.19100',{exact:true}).count(),0);
  for(const action of ['قبول الطرد','تأكيد الاستلام']){
   await retCapPanel.getByRole('button',{name:action,exact:true}).click();
   await captain.getByText('تم تحديث حالة طلب وصل لي #'+retParcel.id,{exact:false}).waitFor({timeout:30000});
   if(action==='قبول الطرد'){
    await retCapPanel.getByText('تفاصيل الاستلام: البوابة الشمالية - الدور 2',{exact:true}).waitFor();
    await retCapPanel.getByText('إحداثيات الاستلام: 15.35470, 44.20660',{exact:true}).waitFor();
    await retCapPanel.getByText('تفاصيل التسليم: مقابل الصيدلية - شقة 4',{exact:true}).waitFor();
    await retCapPanel.getByText('إحداثيات التسليم: 15.36940, 44.19100',{exact:true}).waitFor();
   }
  }

  // First exception attempt -> Operator opens resolve modal -> Captain retries -> Operator gets 409.
  await retCapPanel.getByRole('button',{name:'تعذّر التسليم',exact:true}).click();
  await retCapPanel.getByRole('button',{name:'رفض الاستلام',exact:true}).click();
  await retCapPanel.getByRole('button',{name:'تسجيل تعذّر التسليم',exact:true}).click();
  await captain.getByText('تم تسجيل تعذّر التسليم لطلب وصل لي #'+retParcel.id+'.',{exact:true}).waitFor({timeout:30000});

  await op.getByRole('button',{name:'تحديث الطلبات',exact:true}).click();
  await retOpRow.getByText('رفض المستلم الاستلام (1)',{exact:true}).waitFor({timeout:30000});
  await retOpRow.getByRole('button',{name:'إغلاق التعذّر',exact:true}).click();
  const staleResolveDialog=op.getByRole('dialog');
  await staleResolveDialog.getByText('سبب التعذّر: رفض المستلم الاستلام (محاولة 1)',{exact:true}).waitFor();

  await retCapPanel.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
  await captain.getByText('تم تحديث حالة طلب وصل لي #'+retParcel.id+' إلى «قيد التوصيل».',{exact:true}).waitFor({timeout:30000});

  const staleResolve=op.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/'+retParcel.id+'/exception/resolve')&&r.request().method()==='POST');
  await staleResolveDialog.getByRole('button',{name:'تأكيد الإغلاق',exact:true}).click();
  assert.equal((await staleResolve).status(),409);
  await op.getByText('تغيّرت بيانات الغرض أو لم يعد في حالة تعذّر التسليم. تم تحديث القائمة.',{exact:true}).waitFor({timeout:30000});
  await retOpRow.getByText('في الطريق',{exact:true}).waitFor({timeout:30000});

  // Second exception attempt -> Operator closes as returned with operational note.
  await retCapPanel.getByRole('button',{name:'تعذّر التسليم',exact:true}).click();
  await retCapPanel.getByRole('button',{name:'عنوان غير صحيح',exact:true}).click();
  await retCapPanel.getByLabel('ملاحظة (اختيارية)',{exact:true}).fill('العنوان غير موجود');
  await retCapPanel.getByRole('button',{name:'تسجيل تعذّر التسليم',exact:true}).click();
  await captain.getByText('تم تسجيل تعذّر التسليم لطلب وصل لي #'+retParcel.id+'.',{exact:true}).waitFor({timeout:30000});

  await op.getByRole('button',{name:'تحديث الطلبات',exact:true}).click();
  await retOpRow.getByText('العنوان غير واضح أو غير صحيح (2) — العنوان غير موجود',{exact:true}).waitFor({timeout:30000});
  await retOpRow.getByRole('button',{name:'إغلاق التعذّر',exact:true}).click();
  const finalResolveDialog=op.getByRole('dialog');
  await finalResolveDialog.getByText('سبب التعذّر: العنوان غير واضح أو غير صحيح (محاولة 2)',{exact:true}).waitFor();
  await finalResolveDialog.getByPlaceholder('ملاحظة تشغيلية اختيارية للعميل').fill('إعادة الطرد للمرسل بعد تعذّر التسليم');
  const resolved=op.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/'+retParcel.id+'/exception/resolve')&&r.request().method()==='POST');
  await finalResolveDialog.getByRole('button',{name:'تأكيد الإغلاق',exact:true}).click();
  assert.equal((await resolved).status(),200);
  await finalResolveDialog.waitFor({state:'hidden'});
  await retOpRow.getByText('مرتجع',{exact:true}).waitFor({timeout:30000});
  await retOpRow.getByText('العنوان غير واضح أو غير صحيح (2) — العنوان غير موجود',{exact:true}).waitFor();

  // Verify durable readback in Captain and Customer history.
  const capHistPanel=captain.getByTestId('captain-parcel-'+retParcel.id);
  await capHistPanel.getByText('مرتجع',{exact:true}).waitFor({timeout:30000});
  await capHistPanel.getByText('ملاحظة المشغل: إعادة الطرد للمرسل بعد تعذّر التسليم',{exact:true}).waitFor();
  await capHistPanel.getByText('آخر تعذّر تسليم (2): عنوان غير صحيح — العنوان غير موجود',{exact:true}).waitFor();

  await buyer.getByRole('button',{name:'تحديث',exact:true}).click();
  await retCustCard.getByText('مرتجع',{exact:true}).waitFor({timeout:30000});
  await retCustCard.getByText('ملاحظة: إعادة الطرد للمرسل بعد تعذّر التسليم',{exact:true}).waitFor();
  await retCustCard.getByText('تعذّر التسليم (2): عنوان غير صحيح — العنوان غير موجود',{exact:true}).waitFor();
  console.log('PASS Operator resolves parcel exception as returned with 409 conflict recovery and cross-role history readback');

  await buyer.route('**/logistics/parcels',route=>route.request().method()==='POST'
   ?route.fulfill({status:400,json:{error:'invalid area'}}):route.continue());
  for(const [label,value] of [['عنوان الاستلام','عنوان محفوظ'],['عنوان التسليم','وجهة محفوظة'],
   ['اسم المستلم','مستلم محفوظ'],['وصف الغرض','وصف محفوظ']]) await buyer.getByLabel(label,{exact:true}).fill(value);
  for(const [label,value] of [['خط عرض الاستلام','15.35'],['خط طول الاستلام','44.2'],
   ['خط عرض التسليم','15.36'],['خط طول التسليم','44.21']]) await buyer.getByLabel(label,{exact:true}).fill(value);
  await buyer.getByRole('button',{name:'إرسال طلب وصل لي',exact:true}).click();
  await buyer.getByText('لم يقبل الخادم بيانات الغرض. راجع البيانات ومناطق الخدمة المحدّثة ثم أعد إرسال المحاولة نفسها.',{exact:true}).waitFor();
  await expect(buyer.getByLabel('عنوان الاستلام',{exact:true})).toHaveValue('عنوان محفوظ');
  await expect(buyer.getByLabel('وصف الغرض',{exact:true})).toHaveValue('وصف محفوظ');
  await buyer.unroute('**/logistics/parcels');
  console.log('PASS assigned parcel is read-only for Operator and Captain completes custody transitions');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(error=>{console.error(error.message);process.exitCode=1;});
