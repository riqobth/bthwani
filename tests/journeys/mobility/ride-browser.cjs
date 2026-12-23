// Run against the isolated synthetic preview. Input contains origins and role credentials.
const assert = require('node:assert/strict');
const {verifyDirections} = require('./directions.cjs');
const {verifyHistoryPage} = require('./history-page.cjs');
const {readFileSync} = require('node:fs');
const {randomUUID} = require('node:crypto');
const {launchBrowser} = require('../_shared/browser-launch.cjs');
const {BrowserCoverage} = require('../_shared/browser-coverage.cjs');
const {serveFixtureRole} = require('../_shared/fixture-role-bundle.cjs');

async function login(page,origin,credentials,role) {
  await page.goto(origin + (role==='customer'?'/?account=1':'/?page=rides'));
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  if(role==='customer'){
    await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
    await page.getByRole('button',{name:'خدمة الطرود',exact:true}).click();
    await page.getByTestId('customer-parcels-panel').waitFor();
    await page.reload();
    await page.getByTestId('customer-parcels-panel').waitFor();
    assert.equal(await page.getByLabel('كلمة المرور',{exact:true}).count(),0);
    await page.getByRole('button',{name:'العودة إلى المتاجر',exact:true}).click();
    await page.getByRole('button',{name:'حسابي',exact:true}).first().click();
    await page.getByRole('button',{name:'خدمة نقل الركاب',exact:true}).click();
    assert.equal(await page.getByLabel('كلمة المرور',{exact:true}).count(),0);
  }
  await page.getByTestId(`${role}-rides-panel`).waitFor();
}

async function verify() {
  const {customerOrigin,captainOrigin,customer,captain,operator} = JSON.parse(readFileSync(0,'utf8'));
  const fixture=process.argv[2]==='--fixture';
  if(fixture)assert.equal(customerOrigin,captainOrigin);
  else {
    assert.match(customerOrigin,/^http:\/\/customer\.localhost:[0-9]+$/);
    assert.match(captainOrigin,/^http:\/\/captain\.localhost:[0-9]+$/);
  }
  const browser = await launchBrowser();
  const coverage=new BrowserCoverage();
  try {
    const buyer = await browser.newPage();
    const driver = await browser.newPage();
    if(fixture){
      for(const [page,origin,role] of [[buyer,customerOrigin,'customer'],[driver,captainOrigin,'captain']]){
        await serveFixtureRole(page,origin,role);
        await coverage.start(page,role,origin);
      }
    }
    await buyer.route('**/mobility/rides/history*',route=>route.request().method()==='GET'
      ?route.fulfill({status:503,json:{error:'unavailable'}}):route.continue(),{times:1});
    await login(buyer,customerOrigin,customer,'customer');
    await buyer.getByText('تعذّر تحميل سجل الرحلات أو مناطق الخدمة. أعد المحاولة.',{exact:true}).waitFor();
    await buyer.getByRole('button',{name:'إعادة تحميل بيانات الرحلات',exact:true}).click();
    await login(driver,captainOrigin,captain,'captain');
    const firstPin=buyer.getByRole('button',{name:/^استخدام عنوان محفوظ للانطلاق — عنوان متطابق.*15\.2, 44\.2$/});
    const secondPin=buyer.getByRole('button',{name:/^استخدام عنوان محفوظ للانطلاق — عنوان متطابق.*15\.3, 44\.2$/});
    await firstPin.click();
    await buyer.getByLabel('تفاصيل الوصول للانطلاق (اختياري)',{exact:true}).fill('بوابة أولى');
    await buyer.getByLabel('تفاصيل الوصول للوجهة (اختياري)',{exact:true}).fill('بوابة الوجهة');
    await secondPin.click();
    assert.equal(await buyer.getByLabel('تفاصيل الوصول للانطلاق (اختياري)',{exact:true}).inputValue(),'');
    assert.equal(await buyer.getByLabel('تفاصيل الوصول للوجهة (اختياري)',{exact:true}).inputValue(),'بوابة الوجهة');
    await buyer.getByLabel('تفاصيل الوصول للوجهة (اختياري)',{exact:true}).fill('');
    assert.equal(await firstPin.getAttribute('aria-pressed'),'false');
    assert.equal(await secondPin.getAttribute('aria-pressed'),'true');
    assert.equal(await buyer.getByLabel('خط عرض الانطلاق (اختياري)',{exact:true}).inputValue(),'15.3');
    for (const [label,field] of [['استخدام عنوان محفوظ للانطلاق','عنوان الانطلاق'],['استخدام عنوان محفوظ للوصول','عنوان الوصول']]) {
      const choice=buyer.getByRole('button',{name:new RegExp(`^${label} — عنوان اختبار المسار.*شارع محفوظ للاختبار$`)});
      assert.equal(await buyer.getByRole('button',{name:new RegExp(`^${label} — عنوان اختبار المسار.*شارع محفوظ آخر$`)}).count(),1);
      await choice.focus();
      await choice.press('Enter');
      assert.equal(await buyer.getByLabel(field,{exact:true}).inputValue(),'شارع محفوظ للاختبار');
      const endpoint=field==='عنوان الانطلاق'?'الانطلاق':'الوصول';
      assert.equal(await buyer.getByLabel('خط عرض '+endpoint+' (اختياري)',{exact:true}).inputValue(),'15.1234567');
      assert.equal(await buyer.getByLabel('خط طول '+endpoint+' (اختياري)',{exact:true}).inputValue(),'44.1234567');
    }
    await buyer.getByLabel('خط عرض الانطلاق (اختياري)',{exact:true}).fill('15.3');
    await buyer.getByLabel('خط طول الانطلاق (اختياري)',{exact:true}).fill('44.2');
    await buyer.getByLabel('خط عرض الوصول (اختياري)',{exact:true}).fill('15.4');
    await buyer.getByLabel('خط طول الوصول (اختياري)',{exact:true}).fill('44.3');
    await buyer.getByLabel('عنوان الانطلاق',{exact:true}).fill('عنوان انطلاق جديد');
    assert.equal(await buyer.getByLabel('خط عرض الانطلاق (اختياري)',{exact:true}).inputValue(),'');
    assert.equal(await buyer.getByLabel('خط طول الانطلاق (اختياري)',{exact:true}).inputValue(),'');
    assert.equal(await buyer.getByLabel('خط عرض الوصول (اختياري)',{exact:true}).inputValue(),'15.4');
    await buyer.getByRole('button',{name:/^استخدام عنوان محفوظ للوصول — عنوان اختبار المسار.*شارع محفوظ آخر$/}).click();
    assert.equal(await buyer.getByLabel('خط عرض الوصول (اختياري)',{exact:true}).inputValue(),'');
    assert.equal(await buyer.getByLabel('خط طول الوصول (اختياري)',{exact:true}).inputValue(),'');
    console.log('PASS Ride location changes clear only their own coordinates');
    if(process.env.BTHWANI_SERVICE_ADDRESS_CAPTURE) {
      const viewport=buyer.viewportSize();
      await buyer.setViewportSize({width:390,height:850});
      await buyer.getByLabel('عنوان الوصول',{exact:true}).scrollIntoViewIfNeeded();
      await buyer.screenshot({path:process.env.BTHWANI_SERVICE_ADDRESS_CAPTURE});
      if(viewport) await buyer.setViewportSize(viewport);
    }
    for(const field of ['عنوان الانطلاق','عنوان الوصول']) await buyer.getByLabel(field,{exact:true}).fill('');
    console.log('PASS Ride saved addresses populate both editable endpoints');
    const marker = randomUUID().slice(0,8);
    await buyer.getByLabel('عنوان الانطلاق',{exact:true}).fill(`نقطة اختبار ${marker}`);
    await buyer.getByLabel('عنوان الوصول',{exact:true}).fill(`وجهة اختبار ${marker}`);
    let ride;
    let requestId;
    let writes=0;
    let failTracking=false;
    await buyer.route('**/mobility/rides/history*',async route=>{
      if(failTracking)return route.fulfill({status:503,json:{error:'unavailable'}});
      return route.continue();
    });
    await buyer.route('**/mobility/rides',async route=>{
      if(route.request().method()!=='POST')return route.continue();
      assert.equal(++writes,1,'A lost response must not replay a ride request');
      requestId=route.request().postDataJSON().requestId;
      assert.match(requestId,/^[0-9a-f-]{36}$/);
      const response=await route.fetch();
      assert.equal(response.status(),201);
      ride=await response.json();
      await route.abort();
    });
    await buyer.getByRole('button',{name:'طلب الرحلة',exact:true}).click();
    await buyer.getByText('لم يتأكد إرسال الطلب. راجع سجل الرحلات قبل إعادة المحاولة.',{exact:true}).waitFor();
    assert.ok(Number.isSafeInteger(ride?.id));
    await buyer.getByText(`رحلة #${ride.id}`,{exact:true}).waitFor();
    await buyer.route('**/mobility/rides/history*',route=>route.request().method()==='GET'
      ?route.fulfill({status:403,json:{error:'forbidden'}}):route.continue(),{times:1});
    await buyer.getByText('انتهت صلاحية الوصول إلى سجل الرحلات. تحقّق من حسابك وأعد تحميل السجل.',{exact:true}).waitFor({timeout:30000});
    assert.equal(await buyer.getByText(`رحلة #${ride.id}`,{exact:true}).count(),0);
    await buyer.getByRole('button',{name:'إعادة تحميل بيانات الرحلات',exact:true}).click();
    await buyer.getByText(`رحلة #${ride.id}`,{exact:true}).waitFor();
    console.log('PASS Denied ride tracking clears private history until reloaded');
    const op=await browser.newPage({viewport:{width:1280,height:850}});
    if(fixture) {
      await serveFixtureRole(op,customerOrigin,'operator');
      await coverage.start(op,'operator',customerOrigin);
    }
    await op.goto(`${customerOrigin}/#/mobility`);
    await op.getByLabel('البريد الإلكتروني',{exact:true}).fill(operator[0]);
    await op.getByLabel('كلمة المرور',{exact:true}).fill(operator[1]);
    await op.getByRole('button',{name:'دخول',exact:true}).click();
    const quoteFare=async (id,amount)=>{
      const row=op.getByRole('row').filter({hasText:`#${id}`});
      await row.getByRole('button',{name:'تحديد الأجرة',exact:true}).click();
      const dialog=op.getByRole('dialog');
      await dialog.getByLabel('المبلغ',{exact:true}).fill(amount);
      const quoted=op.waitForResponse(r=>new URL(r.url()).pathname===`/operator/mobility/rides/${id}/quote` && r.request().method()==='POST');
      await dialog.getByRole('button',{name:'إرسال عرض الأجرة',exact:true}).click();
      assert.equal((await quoted).status(),200);
    };
    const approveFare=async id=>{
      await quoteFare(id,'15.00');
      const card=buyer.getByText(`رحلة #${id}`,{exact:true}).locator('..').locator('..');
      await buyer.getByRole('button',{name:'تحديث',exact:true}).first().click();
      await card.getByRole('button',{name:'مراجعة الأجرة',exact:true}).click();
      if(id===ride.id){
        await quoteFare(id,'16.00');
        const stale=buyer.waitForResponse(r=>new URL(r.url()).pathname===`/mobility/rides/${id}/approve-fare`&&r.request().method()==='POST');
        await card.getByRole('button',{name:'تأكيد الموافقة على الأجرة',exact:true}).click();
        assert.equal((await stale).status(),409);
        await buyer.getByText('تغيّرت تفاصيل الرحلة. راجع الأجرة المحدّثة قبل الموافقة.',{exact:true}).waitFor();
        await card.getByText(/تغيّرت الأجرة من .* إلى .*راجع الأجرة الجديدة/).waitFor();
        await card.getByRole('button',{name:'مراجعة الأجرة',exact:true}).click();
        let writes=0;
        await buyer.route(`**/mobility/rides/${id}/approve-fare`,async route=>{
          writes++;const response=await route.fetch();assert.equal(response.status(),200);
          await route.abort('failed');
        });
        await card.getByRole('button',{name:'تأكيد الموافقة على الأجرة',exact:true}).click();
        await card.getByText('تمت الموافقة على الأجرة.',{exact:true}).waitFor();
        assert.equal(writes,1);
        await buyer.unroute(`**/mobility/rides/${id}/approve-fare`);
        console.log('PASS Changed ride fare requires new consent and lost approval recovers without replay');
        return;
      }
      await card.getByRole('button',{name:'تأكيد الموافقة على الأجرة',exact:true}).click();
      await card.getByText('تمت الموافقة على الأجرة.',{exact:true}).waitFor();
    };
    await approveFare(ride.id);
    failTracking=true;
    const card = driver.getByText(`رحلة #${ride.id}`,{exact:true}).locator('..').locator('..');
    for (const [label,status] of [
      ['قبول الرحلة','assigned'],['وصلت لنقطة الانطلاق','arrived'],
      ['بدء الرحلة','in_progress'],['إكمال الرحلة','completed'],
    ]) {
      if(status==='assigned') {
        await driver.getByRole('button',{name:'تحديث الآن',exact:true}).click();
        await card.getByRole('button',{name:label,exact:true}).waitFor();
        assert.equal(await card.getByText('من: نقطة اختبار '+marker,{exact:true}).count(),0);
        assert.equal(await card.getByText('إلى: وجهة اختبار '+marker,{exact:true}).count(),0);
      }
      if(status==='assigned') assert.equal(await card.getByRole('button',{name:'الاتجاهات إلى نقطة الانطلاق',exact:true}).count(),0);
      if(status==='arrived') await verifyDirections(driver,card,'الاتجاهات إلى نقطة الانطلاق',`نقطة اختبار ${marker}`);
      if(status==='in_progress') await verifyDirections(driver,card,'الاتجاهات إلى نقطة الانطلاق',`نقطة اختبار ${marker}`);
      if(status==='completed') await verifyDirections(driver,card,'الاتجاهات إلى الوجهة',`وجهة اختبار ${marker}`);
      const changed = driver.waitForResponse(r=>new URL(r.url()).pathname===`/captain/rides/${ride.id}/transition` && r.request().method()==='POST');
      await card.getByRole('button',{name:label,exact:true}).click();
      const result = await changed;
      assert.equal(result.status(),200);
      assert.equal((await result.json()).status,status);
      if(status==='assigned') await card.getByText('من: نقطة اختبار '+marker,{exact:true}).waitFor();
    }
    await buyer.getByText(`رحلة #${ride.id}`,{exact:true}).waitFor();
    const buyerCard = buyer.getByText(`رحلة #${ride.id}`,{exact:true}).locator('..').locator('..');
    await buyer.getByText('تعذّر تحديث حالة الرحلات. أعد المحاولة أو انتظر التحديث التلقائي.',{exact:true}).waitFor({timeout:30000});
    failTracking=false;
    await buyerCard.getByText('مكتملة',{exact:true}).waitFor({timeout:30000});
    await buyerCard.getByText('إيصال الرحلة',{exact:true}).waitFor();
    await buyerCard.getByText(/الأجرة النهائية:/).waitFor();
    await buyerCard.getByText('لا يثبت هذا الإيصال تحصيل الدفع.',{exact:true}).waitFor();
    const ratingSearch=buyer.getByLabel('البحث برقم الرحلة في السجل',{exact:true});
    const searched=buyer.waitForResponse(r=>new URL(r.url()).pathname==='/mobility/rides/history'&&new URL(r.url()).searchParams.get('id')===String(ride.id));
    await ratingSearch.fill(String(ride.id));
    assert.equal((await searched).status(),200);
    await buyerCard.getByRole('button',{name:'5',exact:true}).waitFor();
    await buyer.route(`**/mobility/rides/${ride.id}/rating`,route=>route.fulfill({status:403,json:{error:'forbidden'}}),{times:1});
    await buyerCard.getByRole('button',{name:'5',exact:true}).click();
    await buyerCard.getByRole('button',{name:'تأكيد تقييم 5 من 5',exact:true}).click();
    await buyer.getByText('انتهت صلاحية الوصول إلى سجل الرحلات.',{exact:true}).waitFor();
    assert.equal(await buyerCard.count(),0);
    await buyer.getByRole('button',{name:'إعادة تحميل سجل الرحلات',exact:true}).click();
    await buyerCard.getByRole('button',{name:'5',exact:true}).waitFor();
    let ratingWrites=0;
    await buyer.route(`**/mobility/rides/${ride.id}/rating`,async route=>{
      ratingWrites++;
      const response=await route.fetch();
      assert.equal(response.status(),200);
      await route.abort('failed');
    });
    await buyerCard.getByRole('button',{name:'5',exact:true}).click();
    await buyerCard.getByRole('button',{name:'تأكيد تقييم 5 من 5',exact:true}).click();
    await buyerCard.getByText('تقييم الرحلة: 5 من 5',{exact:true}).waitFor();
    assert.equal(ratingWrites,1);
    await buyer.unroute(`**/mobility/rides/${ride.id}/rating`);
    console.log('PASS Completed ride rating recovers a lost response without replay');
    const rideSearch=buyer.getByLabel('البحث برقم الرحلة في السجل',{exact:true});
    await rideSearch.fill('999999999');
    await buyer.getByText('لا توجد رحلات سابقة مطابقة للبحث.',{exact:true}).waitFor();
    assert.equal(await buyerCard.count(),0);
    await rideSearch.fill(String(ride.id).replace(/[0-9]/g,n=>String.fromCharCode(0x660+Number(n))));
    await buyerCard.getByText('مكتملة',{exact:true}).waitFor();
    await buyer.getByRole('button',{name:'مسح البحث',exact:true}).click();
    assert.equal(await rideSearch.inputValue(),'');
    await verifyHistoryPage(buyer,{endpoint:'/mobility/rides',id:ride.id,label:'رحلة',
      more:'عرض رحلات سابقة إضافية',refresh:'تحديث',search:'البحث برقم الرحلة في السجل',
      denied:'انتهت صلاحية الوصول إلى سجل الرحلات.',reload:'إعادة تحميل سجل الرحلات'});
    assert.equal(writes,1);
    await buyer.route('**/mobility/rides/submissions/'+requestId,
      route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
    await coverage.checkpoint(buyer);await buyer.reload();
    await buyer.getByText('تعذّر التحقق من الطلب المحفوظ. أعد قراءة حالته دون إعادة إرساله.',{exact:true}).waitFor();
    const recovered=buyer.waitForResponse(r=>new URL(r.url()).pathname==='/mobility/rides/submissions/'+requestId&&r.status()===200);
    await buyer.getByRole('button',{name:'تحقّق من حالة طلب الرحلة المحفوظ',exact:true}).click();
    assert.equal((await (await recovered).json()).id,ride.id);
    await buyer.getByText('تم تأكيد طلب الرحلة #'+ride.id+'.',{exact:true}).waitFor();
    assert.equal(writes,1);
    await buyer.unroute('**/mobility/rides');
    await buyer.reload();
    await buyerCard.getByText('إيصال الرحلة',{exact:true}).waitFor();
    await buyerCard.getByText('تقييم الرحلة: 5 من 5',{exact:true}).waitFor();
    await buyerCard.getByText(/الأجرة النهائية:/).waitFor();
    await buyer.getByLabel('عنوان الانطلاق',{exact:true}).fill('نقطة اختبار المراجعة');
    await buyer.getByLabel('تفاصيل الوصول للانطلاق (اختياري)',{exact:true}).fill('أمام مدخل البرج');
    await buyer.getByLabel('خط عرض الانطلاق (اختياري)',{exact:true}).fill('١٥٫٣٥٤٧');
    await buyer.getByLabel('خط طول الانطلاق (اختياري)',{exact:true}).fill('٤٤٫٢٠٦٦');
    await buyer.getByLabel('عنوان الوصول',{exact:true}).fill('وجهة اختبار المراجعة');
    await buyer.getByLabel('تفاصيل الوصول للوجهة (اختياري)',{exact:true}).fill('بجانب البنك');
    await buyer.getByLabel('خط عرض الوصول (اختياري)',{exact:true}).fill('15.3694');
    await buyer.getByLabel('خط طول الوصول (اختياري)',{exact:true}).fill('44.1910');
    const requested=buyer.waitForResponse(r=>new URL(r.url()).pathname==='/mobility/rides'&&r.request().method()==='POST');
    await buyer.getByRole('button',{name:'طلب الرحلة',exact:true}).click();
    const created=await requested;
    assert.equal(created.status(),201);
    const next=await created.json();
    assert.equal(next.pickupAccessNote,'أمام مدخل البرج');
    assert.equal(next.pickupLatitude,15.3547);
    assert.equal(next.pickupLongitude,44.2066);
    assert.equal(next.dropoffAccessNote,'بجانب البنك');
    assert.equal(next.dropoffLatitude,15.3694);
    assert.equal(next.dropoffLongitude,44.191);
    await approveFare(next.id);
    const nextCard=page=>page.getByText(`رحلة #${next.id}`,{exact:true}).locator('..').locator('..');
    await driver.getByRole('button',{name:'تحديث الآن',exact:true}).click();
    assert.equal(await nextCard(driver).getByText('تفاصيل الانطلاق: أمام مدخل البرج',{exact:true}).count(),0);
    assert.equal(await nextCard(driver).getByText('إحداثيات الانطلاق: 15.35470, 44.20660',{exact:true}).count(),0);
    assert.equal(await nextCard(driver).getByText('تفاصيل الوصول: بجانب البنك',{exact:true}).count(),0);
    assert.equal(await nextCard(driver).getByText('إحداثيات الوصول: 15.36940, 44.19100',{exact:true}).count(),0);
    const assigned=driver.waitForResponse(r=>new URL(r.url()).pathname===`/captain/rides/${next.id}/transition`&&r.request().method()==='POST');
    await nextCard(driver).getByRole('button',{name:'قبول الرحلة',exact:true}).click();
    assert.equal((await assigned).status(),200);
    await nextCard(driver).getByText('تفاصيل الانطلاق: أمام مدخل البرج',{exact:true}).waitFor();
    await nextCard(driver).getByText('إحداثيات الانطلاق: 15.35470, 44.20660',{exact:true}).waitFor();
    await nextCard(driver).getByText('تفاصيل الوصول: بجانب البنك',{exact:true}).waitFor();
    await nextCard(driver).getByText('إحداثيات الوصول: 15.36940, 44.19100',{exact:true}).waitFor();
    const stale=buyer.waitForResponse(r=>new URL(r.url()).pathname===`/mobility/rides/${next.id}/cancel`&&r.request().method()==='POST');
    await nextCard(buyer).getByRole('button',{name:'إلغاء الرحلة',exact:true}).click();
    await nextCard(buyer).getByRole('button',{name:'الاحتفاظ بالرحلة',exact:true}).click();
    await nextCard(buyer).getByRole('button',{name:'إلغاء الرحلة',exact:true}).click();
    await nextCard(buyer).getByRole('button',{name:'تأكيد إلغاء الرحلة',exact:true}).click();
    assert.equal((await stale).status(),409);
    await buyer.getByText('تغيّرت حالة الرحلة. تم تحديث القائمة.',{exact:true}).waitFor();
    await nextCard(buyer).getByText('تم قبول الرحلة',{exact:true}).waitFor();
    const cancelPath = `**/mobility/rides/${next.id}/cancel`;
    let cancellationWrites = 0;
    await buyer.route(cancelPath, async route => {
      cancellationWrites++;
      await route.abort('failed');
    });
    await buyer.route('**/mobility/rides/history*', route => route.request().method()==='GET'
      ? route.fulfill({status:503,json:{error:'unavailable'}}) : route.continue(), {times:1});
    await nextCard(buyer).getByRole('button',{name:'إلغاء الرحلة',exact:true}).click();
    await nextCard(buyer).getByRole('button',{name:'تأكيد إلغاء الرحلة',exact:true}).click();
    await buyer.getByText('لم يتأكد إلغاء الطلب وتعذّر تحديث السجل. أعد تحميل السجل للتحقق.',{exact:true}).waitFor();
    assert.equal(cancellationWrites,1);
    assert.equal(await nextCard(buyer).getByRole('button',{name:'إلغاء الرحلة',exact:true}).count(),0);
    await buyer.getByRole('button',{name:'إعادة تحميل بيانات الرحلات',exact:true}).click();
    await nextCard(buyer).getByRole('button',{name:'إلغاء الرحلة',exact:true}).click();
    await nextCard(buyer).getByRole('button',{name:'تأكيد إلغاء الرحلة',exact:true}).click();
    await buyer.getByText('لم يتأكد إلغاء الطلب. راجع الحالة المحدّثة قبل إعادة المحاولة.',{exact:true}).waitFor();
    assert.equal(cancellationWrites,2);
    await buyer.unroute(cancelPath);
    await buyer.route(cancelPath, async route => {
      cancellationWrites++;
      const response = await route.fetch();
      assert.equal(response.status(),200);
      await route.abort('failed');
    });
    await nextCard(buyer).getByRole('button',{name:'إلغاء الرحلة',exact:true}).click();
    await nextCard(buyer).getByRole('button',{name:'تأكيد إلغاء الرحلة',exact:true}).click();
    await buyer.getByText(`تم إلغاء الرحلة #${next.id}.`,{exact:true}).waitFor();
    assert.equal(cancellationWrites,3);
    await buyer.unroute(cancelPath);
    console.log('PASS Ride cancellation reconciles lost responses without automatic writes');
    await buyer.route('**/mobility/rides',route=>route.request().method()==='POST'
      ?route.fulfill({status:400,json:{error:'invalid area'}}):route.continue());
    await buyer.getByLabel('عنوان الانطلاق',{exact:true}).fill('عنوان محفوظ للاختبار');
    await buyer.getByLabel('عنوان الوصول',{exact:true}).fill('وجهة محفوظة للاختبار');
    await buyer.getByRole('button',{name:'طلب الرحلة',exact:true}).click();
    await buyer.getByText('لم يُقبل طلب الرحلة. راجع البيانات ومناطق الخدمة المحدّثة.',{exact:true}).waitFor();
    assert.equal(await buyer.getByLabel('عنوان الانطلاق',{exact:true}).inputValue(),'عنوان محفوظ للاختبار');
    assert.equal(await buyer.getByLabel('عنوان الوصول',{exact:true}).inputValue(),'وجهة محفوظة للاختبار');
    await buyer.unroute('**/mobility/rides');
    console.log('PASS Customer request, Captain lifecycle and Customer completed readback');
    await buyer.getByRole('button',{name:'حسابي',exact:true}).first().click();
    await buyer.getByRole('button',{name:'تسجيل الخروج',exact:true}).click();
    await buyer.getByLabel('البريد الإلكتروني',{exact:true}).waitFor();
    for(const service of ['parcels','rides']){
      await buyer.goto(customerOrigin+'/?'+service+'=1');
      await buyer.getByLabel('كلمة المرور',{exact:true}).waitFor();
      assert.equal(await buyer.getByTestId('customer-'+service+'-panel').count(),0);
    }
    console.log('PASS Customer logout protects both service routes');
  } finally {
    try{await coverage.finishAll()}finally{await browser.close()}
  }
}
verify().catch(error=>{console.error(error);process.exitCode=1;});
