const {serveFixtureRole}=require('../../_shared/fixture-role-bundle.cjs');
const {openMerchantSection,openMerchantSettings}=require('../../_shared/merchant-navigation.cjs');
const { BrowserCoverage } = require('../../_shared/browser-coverage.cjs');
const { launchBrowser } = require('../../_shared/browser-launch.cjs');
const { readFileSync } = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const UUID_V4=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

async function verify() {
  // The disposable fixture supplies credentials over stdin, never in arguments.
  const args = JSON.parse(readFileSync(0,'utf8'));
  const [url,email,password,pickup] = args;
  assert.match(url, /^http:\/\/127\.0\.0\.1:[0-9]+$/);
  const coverage = new BrowserCoverage();
  const browser = await launchBrowser();
  async function openCustomer(custEmail, custPassword) {
    const custContext = await browser.newContext();
    const custPage = await custContext.newPage();
    const custRoot = path.resolve(process.env.BTHWANI_WORKTREE, 'apps', 'customer', 'dist');
    await custPage.route(url + '/**', route => {
      const pathname = new URL(route.request().url()).pathname;
      if (pathname === '/' || /^\/store\/[0-9]+$/.test(pathname)) return route.fulfill({ path: path.join(custRoot, 'index.html') });
      if (pathname.startsWith('/_expo/') || pathname.startsWith('/assets/')) {
        const file = path.resolve(custRoot, '.' + pathname);
        assert.ok(file.startsWith(custRoot + path.sep));
        return route.fulfill({ path: file });
      }
      return route.continue();
    });
    await coverage.start(custPage, 'customer', url);
    await custPage.goto(url+'/?account=1');
    await custPage.getByLabel('البريد الإلكتروني').fill(custEmail);
    await custPage.getByLabel('كلمة المرور').fill(custPassword);
    await custPage.getByText('دخول', { exact: true }).click();
    await custPage.getByText('تسجيل الخروج', { exact: true }).waitFor();
    return custPage;
  }
  try {
    if (process.argv[2] === '--service-areas') {
      const [, merchEmail, merchPassword, storeName, storeId, areaId, areaLabel, custEmail, custPassword, merchantToken] = args;
      const merchContext = await browser.newContext();
      const page = await merchContext.newPage();
      await coverage.start(page, 'merchant', url);
      await serveFixtureRole(page,url,'merchant');
      await page.goto(url);
      await page.getByLabel('البريد الإلكتروني').fill(merchEmail);
      await page.getByLabel('كلمة المرور').fill(merchPassword);
      await page.getByText('دخول', { exact: true }).click();
      await openMerchantSettings(page,'التوصيل والمناطق',storeName);
      const panel = page.getByTestId('service-areas-settings');
      await panel.waitFor();
      await panel.getByTestId('service-area-choices').getByRole('button', { name: areaLabel, exact: true }).click();
      const saveReq = page.waitForResponse(r => new URL(r.url()).pathname === `/stores/${storeId}/availability` && r.request().method() === 'PUT');
      await panel.getByRole('button', { name: 'حفظ مناطق التوصيل', exact: true }).click();
      const saveResp = await saveReq;
      assert.equal(saveResp.status(), 200);
      const savedAvail = await saveResp.json();
      assert.ok(savedAvail.serviceAreas.some(a => a.serviceAreaId === areaId));
      await page.getByText('تم حفظ مناطق التوصيل المخدومة.', { exact: true }).waitFor();
      // Reproduce an unavailable selected area without bypassing the real save.
      await page.route(url + '/public/service-areas', async route => {
        const result = await route.fetch();
        const rows = (await result.json()).filter(area => area.serviceAreaId !== areaId);
        await route.fulfill({response:result,json:rows});
      });
      await coverage.checkpoint(page);await page.reload();
      await openMerchantSettings(page,'التوصيل والمناطق',storeName);
      const removeMissing = panel.getByRole('button',{name:'إزالة المنطقة رقم '+areaId,exact:true});
      await removeMissing.waitFor();
      const saveAreas = panel.getByRole('button',{name:'حفظ مناطق التوصيل',exact:true});
      assert.equal(await saveAreas.isEnabled(),false);
      await removeMissing.click();
      const clearResponse = page.waitForResponse(r=>new URL(r.url()).pathname===`/stores/${storeId}/availability`&&r.request().method()==='PUT');
      await saveAreas.click();
      const cleared = await clearResponse;
      assert.equal(cleared.status(),200);
      assert.deepEqual((await cleared.json()).serviceAreas,[]);
      await page.unroute(url + '/public/service-areas');
      await coverage.checkpoint(page);await page.reload();
      await openMerchantSettings(page,'التوصيل والمناطق',storeName);
      await panel.getByTestId('service-area-choices').getByRole('button',{name:areaLabel,exact:true}).click();
      const restoreResponse = page.waitForResponse(r=>new URL(r.url()).pathname===`/stores/${storeId}/availability`&&r.request().method()==='PUT');
      await saveAreas.click();
      assert.equal((await restoreResponse).status(),200);
      await page.getByText('تم حفظ مناطق التوصيل المخدومة.', {exact:true}).waitFor();
      console.log('PASS Merchant can remove an unavailable selected service area and save the remaining selection');

      const custPage = await openCustomer(custEmail, custPassword);
      await custPage.getByRole('button',{name:'مناطق التوصيل',exact:true}).click();
      const areaFilter = custPage.getByRole('button', { name: areaLabel, exact: true });
      await areaFilter.waitFor();
      await areaFilter.click();
      await custPage.getByText(`${areaLabel} (1)`, { exact: true }).waitFor();
      await custPage.route(url + '/public/service-areas',async route=>{
        const result=await route.fetch();
        const rows=(await result.json()).filter(area=>area.serviceAreaId!==areaId);
        await route.fulfill({response:result,json:rows});
      });
      await custPage.getByRole('button',{name:'تحديث المتاجر',exact:true}).click();
      await custPage.getByText('منطقة الخدمة المختارة غير ظاهرة حاليًا',{exact:false}).waitFor();
      await custPage.getByRole('button',{name:'إلغاء التصفية',exact:true}).click();
      await custPage.unroute(url + '/public/service-areas');
      await custPage.getByRole('button',{name:'تحديث المتاجر',exact:true}).click();
      await areaFilter.waitFor();
      console.log('PASS Customer can clear a selected area missing from the refreshed catalogue');
      const shop=custPage.getByTestId(`market-store-${storeId}`);
      await shop.getByText(storeName,{exact:true}).waitFor();
      await shop.getByRole('button',{name:'تصفّح المتجر',exact:true}).click();
      await custPage.getByText(`مناطق التوصيل: ${areaLabel}`, { exact: true }).waitFor();
      await custPage.getByRole('button', { name: /^إضافة / }).first().click();
      const handoverChoice = custPage.getByTestId('checkout-handover-choice');
      await handoverChoice.waitFor();
      const bthwaniCaptain = handoverChoice.getByRole('button', { name: 'كابتن بثواني', exact: true });
      const storeCaptain = handoverChoice.getByRole('button', { name: 'كابتن المتجر', exact: true });
      const customerPickup = handoverChoice.getByRole('button', { name: 'الاستلام من المتجر', exact: true });
      assert.equal(await bthwaniCaptain.count(), 1);
      assert.equal(await storeCaptain.count(), 1);
      assert.equal(await customerPickup.count(), 1);
      await bthwaniCaptain.click();
      assert.equal(await bthwaniCaptain.getAttribute('aria-pressed'), 'true');
      await custPage.getByLabel('اسم المستلم').fill('سالم المتصفح');
      await custPage.getByLabel('عنوان التوصيل').fill('شارع المعلا 7');
      const orderRespPromise = custPage.waitForResponse(r => r.url() === `${url}/orders` && r.request().method() === 'POST');
      await custPage.getByRole('button', { name: 'تأكيد الطلب', exact: true }).click();
      const orderResp = await orderRespPromise;
      assert.equal(orderResp.status(), 200);
      const createdOrder = await orderResp.json();
      assert.equal(createdOrder.handoverMethod, 'delivery');
      assert.equal(createdOrder.deliverySource, 'bthwani');
      assert.equal(createdOrder.deliveryDestination?.recipientName, 'سالم المتصفح');
      await custPage.getByRole('button',{name:'طلباتي',exact:true}).click();
      await custPage.getByText(`توصيل إلى: ${areaLabel} · سالم المتصفح · شارع المعلا 7`, { exact: true }).waitFor();
      console.log('PASS Merchant assigns Store service areas and Customer filters, views, and checks out with delivery destination');
      const orderCard = custPage.getByText('طلب رقم '+createdOrder.id,{exact:true}).locator('..');
      await orderCard.getByRole('button',{name:'الدفع بالمحفظة',exact:true}).click();
      const holdResponse = custPage.waitForResponse(r => r.url() === url+'/orders/'+createdOrder.id+'/pay' && r.request().method()==='POST');
      await orderCard.getByRole('button',{name:/^تأكيد حجز /}).click();
      const holdResult = await holdResponse;
      assert.equal(holdResult.status(),200,await holdResult.text());
      for (const [action,revision] of [['accept','1'],['mark_ready','2']]) {
        const result = await fetch(url+'/stores/'+storeId+'/orders/'+createdOrder.id+'/transition', {
          method:'POST', headers:{'X-Session-Token':merchantToken,'Content-Type':'application/json'},
          body:JSON.stringify({action,revision}),
        });
        assert.equal(result.status,200);
      }
      await orderCard.getByText('جاهز للاستلام',{exact:true}).waitFor();
      await orderCard.getByRole('button',{name:'إلغاء الطلب',exact:true}).click();
      const releaseResponse = custPage.waitForResponse(r => r.url() === url+'/orders/'+createdOrder.id+'/cancel' && r.request().method()==='POST');
      await orderCard.getByRole('button',{name:'تأكيد الإلغاء',exact:true}).click();
      const cancelled = await releaseResponse;
      assert.equal(cancelled.status(),200);
      const release = await cancelled.json();
      assert.equal(release.status,'cancelled');
      assert.equal(release.paymentStatus,'released');
      assert.deepEqual(release.deliveryDestination,createdOrder.deliveryDestination);
      await orderCard.getByText('أُعيد المبلغ إلى المحفظة',{exact:true}).waitFor();
      console.log('PASS Customer cancels a ready delivery before assignment and sees the original funds released');
      return;
    }
    const context = await browser.newContext();
    const page = await context.newPage();
    await coverage.start(page, 'merchant', url);
    await serveFixtureRole(page,url,'merchant');
    await page.goto(url);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByText('دخول', { exact: true }).click();
    if (pickup) {
      const custPage = await openCustomer(pickup.customer[0], pickup.customer[1]);
      await custPage.getByRole('button',{name:'طلباتي',exact:true}).click();
      const pickupCard = custPage.getByText('طلب رقم '+pickup.committedOrderId,{exact:true}).locator('..');
      await pickupCard.getByText('طريقة التسليم: الاستلام من المتجر',{exact:true}).waitFor();
      await pickupCard.getByText('جاهز للاستلام',{exact:true}).waitFor();
      assert.equal(await pickupCard.getByText('التوصيل غير متاح حاليًا لهذا المتجر',{exact:true}).count(),0,
        'a committed pickup must not display a Store delivery warning');
      assert.equal(await pickupCard.getByRole('button',{name:'طلب توصيل بعد الدفع',exact:true}).count(),0,
        'a committed pickup must not allow changing to delivery');
      console.log('PASS Customer sees only the committed pickup method without delivery controls');
      // Customer qualification uses a separate foreground tab. Refocus
      // Merchant before selecting a Store so its focus restoration cannot
      // discard the selection made by the first click.
      await page.bringToFront();
      await openMerchantSection(page,'الطلبات',pickup.name);
      const warning = page.getByText('الاستلام من المتجر غير متاح. يمكن للعميل إلغاء الطلب وإعادة المراجعة.', {exact:true});
      await warning.first().waitFor();
      const card = page.getByText(new RegExp('طلب #'+pickup.orderId+' —')).locator('..');
      const complete = card.getByRole('button', {name:'إكمال الطلب',exact:true});
      assert.equal(await complete.count(), 0);
      const committed = page.getByText(new RegExp('طلب #'+pickup.committedOrderId+' —')).locator('..');
      const completeCommitted = committed.getByRole('button', {name:'إكمال الطلب',exact:true});
      const completionResponse = page.waitForResponse(r => r.url() === url+'/stores/'+pickup.storeId+'/orders/'+pickup.committedOrderId+'/transition' && r.request().method() === 'POST');
      await completeCommitted.click();
      const completion = await completionResponse;
      assert.equal(completion.status(), 200);
      const completedOrder = await completion.json();
      assert.equal(completedOrder.status, 'completed');
      assert.equal(completedOrder.handoverMethod, 'pickup');
      console.log('PASS Merchant completes committed pickup while new pickup is disabled');
      // A different session re-enables pickup while this order is visible.
      const {acceptingOrders,pauseReason,deliveryEnabled,revision} = pickup.methods;
      const restored = await fetch(url+'/stores/'+pickup.storeId+'/availability', {
        method:'PUT', headers:{'X-Session-Token':pickup.token,'Content-Type':'application/json'},
        body:JSON.stringify({acceptingOrders,pauseReason,pickupEnabled:true,deliveryEnabled,revision}),
      });
      assert.equal(restored.status, 200);
      await page.getByText('تحديث الطلبات والتوصيل', {exact:true}).click();
      await complete.waitFor();
      assert.equal(await warning.count(), 0);
      console.log('PASS Merchant order refresh restores pickup after an external method change');
      return;
    }
    const name = 'مسودة اختبار ' + Date.now();
    const requests = [];
    let committed;
    await page.route(url + '/stores', async route => {
      if (route.request().method() !== 'POST') return route.continue();
      requests.push(route.request().postDataJSON());
      assert.match(requests.at(-1).requestId,UUID_V4);

      const response = await route.fetch({ maxRedirects: 0 });
      assert.equal(response.status(), 200);
      const saved = await response.json();
      if (requests.length !== 1) {
        assert.deepEqual(saved, committed);
        return route.fulfill({response});
      }
      const read = await context.request.get(url+'/stores/'+saved.id);
      assert.equal(read.status(),200);
      committed = await read.json();
      assert.deepEqual(committed, saved);
      assert.equal(committed.name, name);
      await route.abort();
    });
    await page.getByLabel('اسم المتجر الجديد').fill(name);
    await page.getByText('إنشاء مسودة', { exact: true }).click();
    await page.getByText('تعذر تأكيد النتيجة.', {exact:false}).waitFor();
    const restored = page.waitForResponse(r=>r.url()===url+'/stores'&&r.request().method()==='GET');
    await page.evaluate(()=>window.dispatchEvent(new Event('focus')));
    await restored;
    await page.getByRole('button',{name:'إعادة تأكيد الطلب نفسه',exact:true}).click();
    await page.getByText(name, { exact: true }).first().waitFor();
    assert.equal(requests.length, 2);
    assert.deepEqual(requests[0], requests[1]);
    await coverage.checkpoint(page);await page.reload();
    const draft = page.getByText(name, { exact: true });
    await draft.first().waitFor();
    assert.equal(await draft.count(), 1);
    await openMerchantSettings(page,'بيانات المتجر',name);
    const renamed = name + ' جديد';
    await page.getByLabel('اسم المتجر',{exact:true}).fill(renamed);
    await page.getByLabel('النشاط التجاري').fill('مخبز');
    await page.getByLabel('المدينة').fill('عدن');
    await page.getByLabel('العنوان').fill('عنوان تجريبي');
    await page.evaluate(()=>window.dispatchEvent(new Event('focus')));
    await page.getByText('استعدنا تعديلاتك غير المحفوظة.',{exact:true}).waitFor();
    assert.equal(await page.getByLabel('العنوان').inputValue(),'عنوان تجريبي');
    assert.equal(await page.getByLabel('اسم المتجر',{exact:true}).inputValue(),renamed);
    await page.getByRole('button',{name:'حفظ التعديلات',exact:true}).click();
    await page.getByText('تم حفظ المسودة.',{exact:true}).waitFor();
    await page.getByText('إرسال للمراجعة',{exact:true}).click();
    await page.getByText('بانتظار المراجعة · اسحب الطلب لتعديل البيانات.',{exact:true}).waitFor();
    await coverage.checkpoint(page);await page.reload();
    await openMerchantSettings(page,'بيانات المتجر',renamed);
    await page.getByText('بانتظار المراجعة · اسحب الطلب لتعديل البيانات.',{exact:true}).waitFor();
    assert.equal(await page.getByLabel('المدينة',{exact:true}).count(),0);
    await page.getByText('عدن',{exact:true}).waitFor();
    await page.getByText('سحب طلب المراجعة',{exact:true}).click();
    await page.getByRole('button',{name:'حفظ التعديلات',exact:true}).waitFor();
    assert.equal(await page.getByLabel('المدينة',{exact:true}).inputValue(),'عدن');
    await openMerchantSettings(page,'استقبال الطلبات');
    await page.getByText('المتجر يستقبل الطلبات حاليًا',{exact:true}).waitFor();
    const availabilityURL = `${url}/stores/${committed.id}/availability?includeServiceAreas=true&includeDeliverySources=true`;
    const pickupToggle = page.getByRole('button',{name:'الاستلام من المتجر',exact:true});
    const draftPickupChange = async (nextTab='استقبال الطلبات') => {
      await openMerchantSettings(page,'التوصيل والمناطق');
      assert.equal(await pickupToggle.getAttribute('aria-pressed'),'true');
      await pickupToggle.click();
      assert.equal(await pickupToggle.getAttribute('aria-pressed'),'false');
      await openMerchantSettings(page,nextTab);
      await openMerchantSettings(page,'التوصيل والمناطق');
      assert.equal(await pickupToggle.getAttribute('aria-pressed'),'false');
      await pickupToggle.click();
      assert.equal(await pickupToggle.getAttribute('aria-pressed'),'true');
      await openMerchantSettings(page,nextTab);
    };
    const verifyMethods = async (expectedDelivery=true) => {
      const response = await page.request.get(availabilityURL);
      assert.equal(response.status(),200);
      const saved = await response.json();
      assert.equal(saved.pickupEnabled,true);
      assert.equal(saved.deliveryEnabled,expectedDelivery);
    };
    await draftPickupChange();
    await page.getByLabel('سبب الإيقاف المؤقت (اختياري)').fill('جرد سريع');
    await page.getByText('إيقاف استقبال الطلبات مؤقتًا',{exact:true}).click();
    await page.getByText('تم إيقاف استقبال الطلبات مؤقتًا.',{exact:true}).waitFor();
    await page.getByText('استقبال الطلبات متوقف مؤقتًا',{exact:true}).waitFor();
    await page.getByText('السبب الحالي: جرد سريع',{exact:true}).waitFor();
    await verifyMethods();
    await draftPickupChange();
    await page.getByText('فتح استقبال الطلبات',{exact:true}).click();
    await page.getByText('تم فتح استقبال الطلبات.',{exact:true}).waitFor();
    await page.getByText('المتجر يستقبل الطلبات حاليًا',{exact:true}).waitFor();
    await verifyMethods();
    await draftPickupChange('ساعات العمل');
    await page.getByRole('button',{name:'تطبيق ساعات العمل',exact:true}).click();
    const sunday = page.getByTestId('weekly-hours-day-0');
    await sunday.getByRole('button',{name:'إضافة فترة',exact:true}).click();
    await page.getByLabel('الأحد الفترة 1 وقت الفتح',{exact:true}).fill('22:00');
    await page.getByLabel('الأحد الفترة 1 وقت الإغلاق',{exact:true}).fill('02:00');
    const scheduleSave = page.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+committed.id+'/availability'&&r.request().method()==='PUT');
    await page.getByRole('button',{name:'حفظ ساعات العمل',exact:true}).click();
    const scheduleResponse = await scheduleSave;
    assert.equal(scheduleResponse.status(),200);
    const adenNow = new Intl.DateTimeFormat('en-US',{timeZone:'Asia/Aden',weekday:'short',hour:'2-digit',hourCycle:'h23'});
    const {weekday,hour} = Object.fromEntries(adenNow.formatToParts(new Date()).map(part=>[part.type,part.value]));
    const scheduleOpen = (weekday==='Sun' && Number(hour)>=22) || (weekday==='Mon' && Number(hour)<2);
    assert.equal(scheduleResponse.request().postDataJSON().pickupEnabled,true);
    assert.deepEqual(await scheduleResponse.json(),{
      acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,
      storeDeliveryEnabled:true,platformDeliveryEnabled:true,
      scheduleEnabled:true,openNow:scheduleOpen,timeZone:'Asia/Aden',
      weeklyHours:[[{opensAt:'22:00',closesAt:'02:00'}],[],[],[],[],[],[]],closedDates:[],serviceAreas:[],revision:'4',
    });
    await page.getByText('تم حفظ ساعات العمل الأسبوعية.',{exact:true}).waitFor();
    await page.getByText(scheduleOpen?'الجدول مفتوح الآن حسب توقيت عدن.':'الجدول مغلق الآن؛ لن تُقبل طلبات جديدة حتى بداية فترة العمل.',{exact:true}).waitFor();
    await page.getByLabel('الأحد الفترة 1 وقت الفتح',{exact:true}).waitFor();
    console.log('PASS Merchant weekly hours editor saves strict overnight Aden schedule');
    const adenDate = await page.evaluate(() => {
      const parts = Object.fromEntries(new Intl.DateTimeFormat('en-US', {
        timeZone:'Asia/Aden',year:'numeric',month:'2-digit',day:'2-digit',
      }).formatToParts(new Date()).map(part => [part.type,part.value]));
      return `${parts.year}-${parts.month}-${parts.day}`;
    });
    await page.getByLabel('تاريخ الإغلاق الاستثنائي بصيغة YYYY-MM-DD',{exact:true}).fill(adenDate);
    await page.getByRole('button',{name:'إضافة تاريخ',exact:true}).click();
    await draftPickupChange('ساعات العمل');
    const closureSave = page.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+committed.id+'/availability'&&r.request().method()==='PUT');
    await page.getByRole('button',{name:'حفظ تواريخ الإغلاق',exact:true}).click();
    const closureResponse = await closureSave;
    assert.equal(closureResponse.status(),200);
    const closureAvailability = await closureResponse.json();
    assert.equal(closureAvailability.pickupEnabled,true);
    await verifyMethods();
    assert.deepEqual(closureAvailability.closedDates,[adenDate]);
    assert.equal(closureAvailability.revision,'5');
    await page.getByText('تم حفظ تواريخ الإغلاق الاستثنائية.',{exact:true}).waitFor();
    await page.getByTestId(`schedule-closure-${adenDate}`).waitFor();
    await page.getByTestId(`schedule-closure-${adenDate}`).getByRole('button',{name:'حذف',exact:true}).click();
    const closureRemoval = page.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+committed.id+'/availability'&&r.request().method()==='PUT');
    await page.getByRole('button',{name:'حفظ تواريخ الإغلاق',exact:true}).click();
    const removalResponse = await closureRemoval;
    assert.equal(removalResponse.status(),200);
    const removalAvailability = await removalResponse.json();
    assert.deepEqual(removalAvailability.closedDates,[]);
    assert.equal(removalAvailability.revision,'6');
    console.log('PASS Merchant adds and removes exact Asia/Aden schedule closure dates');
    await openMerchantSettings(page,'التوصيل والمناطق');
    await page.getByText('التوصيل',{exact:true}).click();
    await page.getByText('الاستلام من المتجر',{exact:true}).click();
    await page.getByText('يجب تفعيل طريقة خدمة واحدة على الأقل.',{exact:true}).waitFor();
    await page.getByText('حفظ طرق الخدمة',{exact:true}).click();
    await page.getByText('تم تحديث طرق الخدمة المتاحة.',{exact:true}).waitFor();
    await verifyMethods(false);
    await page.getByText('التوصيل',{exact:true}).click();
    await page.getByText('حفظ طرق الخدمة',{exact:true}).click();
    await page.getByText('تم تحديث طرق الخدمة المتاحة.',{exact:true}).waitFor();
    await verifyMethods();
    const other = await page.context().newPage();
    await serveFixtureRole(other,url,'merchant');
    await coverage.start(other, 'merchant', url);
    // Focus the new tab before its document and session are initialized.
    // Refocusing after restoration can remount the workspace mid-click.
    await other.bringToFront();
    // Hold automatic Store-detail hydration until the account menu is open.
    // The account menu belongs to the workspace, not the selected Store.
    let releaseDetail,detailStarted;
    const detailGate=new Promise(resolve=>{releaseDetail=resolve});
    const detailSeen=new Promise(resolve=>{detailStarted=resolve});
    await other.route(url+'/stores/'+committed.id,async route=>{
      if(route.request().method()!=='GET')return route.continue();
      detailStarted();
      await detailGate;
      return route.continue();
    });
    await other.goto(url);
    await other.waitForFunction(()=>document.hasFocus()&&!document.hidden);
    await detailSeen;
    try{
      await other.getByRole('button',{name:'الحساب',exact:true}).click();
      await other.getByTestId('merchant-header-menu').waitFor();
    }finally{releaseDetail()}
    await other.getByRole('button',{name:'تغيير المتجر',exact:true})
      .filter({hasText:renamed}).and(other.locator(':not([aria-disabled="true"]):not([disabled])')).waitFor();
    assert.equal(await other.getByTestId('merchant-header-menu').count(),1,'account menu must survive Store hydration');
    const logoutFlow=other.waitForResponse(r=>new URL(r.url()).pathname==='/me/logout'&&r.status()===204);
    await Promise.all([logoutFlow,other.getByRole('button',{name:'تسجيل الخروج',exact:true}).click()]);
    await other.getByLabel('البريد الإلكتروني').waitFor();
    await page.bringToFront();
    await page.waitForFunction(()=>document.hasFocus()&&!document.hidden);
    // Chromium headless may report both tabs focused without emitting focus.
    // Exercise the actual application listener after the provider logout.
    await page.evaluate(() => window.dispatchEvent(new Event('focus')));
    await page.getByLabel('البريد الإلكتروني').waitFor();
    assert.equal(await page.getByText(renamed,{exact:true}).count(), 0);
    console.log('PASS browser draft retry, edit, submit, withdraw, durable read and cross-tab logout on focus');
  } finally {
    try { await coverage.finishAll(); } finally { await browser.close(); }
  }
}
verify().catch(error => {
  console.error(error.stack || error);
  process.exitCode = 1;
});
