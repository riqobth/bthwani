const assert = require('node:assert/strict');
const { createInterface } = require('node:readline');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openMerchantSection, openMerchantSettings } = require('../_shared/merchant-navigation.cjs');

(async () => {
  const input = createInterface({ input: process.stdin });
  const lines = input[Symbol.asyncIterator]();
  const [origin, email, password, storeName, storeId, orderId] = JSON.parse((await lines.next()).value);
  const signal = async name => { console.log(name); assert.equal((await lines.next()).value, name + '_DONE'); };
  const browser = await launchBrowser();
  try {
    const page = await browser.newPage({ viewport: { width: 1200, height: 850 } });
    page.setDefaultTimeout(12000);
    await serveFixtureRole(page, origin, 'merchant');
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    const settings = () => openMerchantSettings(page, 'استقبال الطلبات', storeName);
    await settings();
    const profile = url => url.origin === origin && url.pathname === '/stores/' + storeId + '/availability';
    const button = name => page.getByRole('button', { name, exact: true });
    const pending = page.getByText('نتيجة تغيير الاستقبال غير محسومة. تحقق من الإعدادات الحالية قبل المتابعة.', { exact: true });
    const verified = page.getByText('تم التحقق من الإعدادات الحالية المطابقة للتغيير.', { exact: true });
    const check = button('التحقق من التغيير');
    const retry = button('إعادة إرسال التغيير نفسه');
    const retain = button('الاحتفاظ بالإعدادات الحالية وإنهاء المحاولة');
    const pause = button('إيقاف استقبال الطلبات مؤقتًا');
    const open = button('فتح استقبال الطلبات');

    // An unrelated unsaved schedule survives a transient availability read.
    await openMerchantSettings(page, 'ساعات العمل', storeName);
    await button('تطبيق ساعات العمل').click();
    await page.getByTestId('weekly-hours-day-0').getByRole('button', { name: 'إضافة فترة', exact: true }).click();
    await page.getByLabel('الأحد الفترة 1 وقت الفتح', { exact: true }).fill('09:00');
    await page.getByLabel('الأحد الفترة 1 وقت الإغلاق', { exact: true }).fill('10:00');
    await settings();

    // The server commits, the response is lost, and the first readback fails.
    let phase = 0;
    await page.route(profile, async route => {
      if (route.request().method() === 'PUT' && phase === 0) {
        const response = await route.fetch(); assert.equal(response.status(), 200);
        phase = 1; return route.abort('failed');
      }
      if (route.request().method() === 'GET' && phase === 1) {
        phase = 2; return route.fulfill({ status: 503, json: { error: 'unavailable' } });
      }
      return route.continue();
    });
    await page.getByLabel('سبب الإيقاف المؤقت (اختياري)').fill('جرد تجريبي');
    await pause.click();
    await pending.waitFor();
    await page.getByText('تعذّر التحقق من إعدادات الاستقبال. احتفظنا بالمحاولة للمراجعة.', { exact: true }).waitFor();
    assert.equal(await retry.count(), 0);
    await openMerchantSection(page, 'الطلبات', storeName);
    await page.getByText('تعذّر التحقق من الاستلام. حدّث الطلبات قبل الإكمال.', { exact: true }).waitFor();
    assert.equal(await button('إكمال الطلب').count(), 0);
    assert.ok(await page.getByText(new RegExp('طلب #' + orderId)).isVisible());
    await button('تحديث الطلبات والتوصيل').click();
    await button('إكمال الطلب').waitFor();
    await settings();
    await check.press('Enter');
    await verified.waitFor();
    await page.getByText('السبب الحالي: جرد تجريبي', { exact: true }).waitFor();
    assert.equal(phase, 2);
    await page.unroute(profile);
    await openMerchantSettings(page, 'ساعات العمل', storeName);
    assert.equal(await page.getByLabel('الأحد الفترة 1 وقت الفتح', { exact: true }).inputValue(), '09:00');
    assert.equal(await page.getByLabel('الأحد الفترة 1 وقت الإغلاق', { exact: true }).inputValue(), '10:00');
    // The preserved schedule can be saved and verified after a lost reply.
    await page.route(profile, async route => {
      if (route.request().method() !== 'PUT') return route.continue();
      const response = await route.fetch(); assert.equal(response.status(), 200);
      return route.abort('failed');
    }, { times: 1 });
    await button('حفظ ساعات العمل').click(); await verified.waitFor();
    await settings();

    // A request that never reached the server retains its exact command
    // through a reload and can be retried once against the same revision.
    let original, replay;
    await page.route(profile, async route => {
      if (route.request().method() !== 'PUT') return route.continue();
      original = route.request().postDataJSON(); return route.abort('failed');
    }, { times: 1 });
    await open.click(); await pending.waitFor(); await retry.waitFor();
    await check.press('Enter'); await retry.waitFor();
    await page.reload(); await settings(); await pending.waitFor(); await retry.waitFor();
    await page.route(profile, async route => {
      if (route.request().method() === 'PUT') replay = route.request().postDataJSON();
      return route.continue();
    });
    await retry.click(); await verified.waitFor(); await pause.waitFor();
    assert.deepEqual(replay, original);
    await page.unroute(profile);

    // A newer independent change resolves the old command as a conflict.
    const drop = async () => {
      await page.route(profile, route => route.request().method() === 'PUT' ? route.abort('failed') : route.continue(), { times: 1 });
    };
    await drop(); await pause.click(); await pending.waitFor();
    await signal('CONCURRENT');
    await check.click();
    await page.getByText('تغيّرت إعدادات الاستقبال. نعرض النسخة الحالية لمراجعتها.', { exact: true }).waitFor();
    await page.getByText('السبب الحالي: تغيير آخر', { exact: true }).waitFor();
    assert.equal(await pending.count(), 0);

    // Retaining current settings advances the revision and fences the lost command.
    await drop(); await open.click(); await pending.waitFor();
    await retain.click();
    await page.getByText('انتهت المحاولة. نعرض الإعدادات الحالية.', { exact: true }).waitFor();
    await open.waitFor();
    await signal('FENCE');

    // A revoked grant cannot read or resend the stored command.
    await drop(); await open.click(); await pending.waitFor();
    await signal('REVOKE');
    await check.click();
    await page.getByText('لم يعد الوصول إلى المتجر متاحًا. حدّث قائمة المتاجر للتحقق من صلاحيتك.', { exact: true }).waitFor();
    assert.equal(await retry.count(), 0);
    assert.equal(await retain.count(), 0);
    assert.equal(await button('الطلبات').count(), 0);
    assert.equal(await page.getByText('Recovery Store', { exact: true }).count(), 0);
    await signal('RESTORE');
    await button('الحساب').click();
    await button('تحديث المتاجر').click();
    await settings(); await pending.waitFor(); await retry.waitFor();
    await retry.click(); await verified.waitFor(); await pause.waitFor();
    await signal('FINAL');
    console.log('PASS availability recovery, revision fence, replay and access restoration');
  } finally {
    input.close();
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
