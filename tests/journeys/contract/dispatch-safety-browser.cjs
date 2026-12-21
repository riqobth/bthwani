const { BrowserCoverage } = require('../_shared/browser-coverage.cjs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openOperatorSection } = require('../_shared/operator-navigation.cjs');
const { openMerchantSection } = require('../_shared/merchant-navigation.cjs');
const { readFileSync } = require('node:fs');
const assert = require('node:assert/strict');

async function verify() {
  const [origin, role, [email, password], storeName, orderId, action] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  const coverage = new BrowserCoverage();
  try {
    const page = await browser.newPage({ viewport: { width: 1280, height: 850 } });
    await serveFixtureRole(page, origin, role);
    await coverage.start(page, role, origin);
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    const button = name => page.getByRole('button', { name, exact: true });
    if (role === 'operator') {
      await openOperatorSection(page, 'الأسطول والمركبات');
      if (storeName === 'place') {
        await page.route(u => u.pathname === '/operator/fleet/vehicle-safety-holds',
          route => route.fulfill({status: 503, json: {error: 'unavailable'}}), {times: 1});
      }
      await button('إدارة الإيقافات').click();
      if (storeName === 'place') {
        await page.getByText('تعذر تحميل سجل إيقافات سلامة المركبات.', {exact: true}).waitFor();
        await button('تحديث السجل').click();
        await button('فرض إيقاف سلامة').click();
        await page.getByRole('dialog').getByRole('combobox').click();
        await page.getByText(/كابتن #5 — Honda/).click();
        await page.getByPlaceholder('سبب الإيقاف (مثال: عطل في المكابح)').fill('Brake issue');
        await page.getByPlaceholder('شروط إعادة التفعيل المطلوبة').fill('Replace brake pads');
        await page.route(u => u.pathname.endsWith('/5/safety-holds'),
          route => route.fulfill({status: 409, json: {error: 'conflict'}}), {times: 1});
        await button('تأكيد الإيقاف').click();
        await page.getByText('تغيّرت نسخة المركبة أو يوجد إيقاف نشط بالفعل. تم تحديث القائمة.', {exact: true}).waitFor();
        await button('فرض إيقاف سلامة').click();
        const placed = page.waitForResponse(r => new URL(r.url()).pathname.endsWith('/5/safety-holds') && r.request().method() === 'POST');
        await button('تأكيد الإيقاف').click();
        const response = await placed;
        assert.equal(response.status(), 200);
        await page.getByText('إيقاف نشط', { exact: true }).waitFor();
        console.log(JSON.stringify({ body: response.request().postDataJSON(), receipt: await response.json() }));
      } else if (storeName === 'release') {
        await page.getByText('إيقاف نشط', { exact: true }).waitFor();
        await button('رفع الإيقاف').click();
        await button('تأكيد الرفع').waitFor();
        assert.equal(await button('تأكيد الرفع').isDisabled(), true);
        await page.getByPlaceholder('ملاحظة التحقق من استيفاء شروط السلامة').fill('Brakes replaced');
        await page.route(u => u.pathname.endsWith('/release'),
          route => route.fulfill({status: 409, json: {error: 'conflict'}}), {times: 1});
        await button('تأكيد الرفع').click();
        await page.getByText('تغيّرت نسخة المركبة أو تم رفع الإيقاف مسبقًا. تم تحديث القائمة.', {exact: true}).waitFor();
        await button('رفع الإيقاف').click();
        await page.getByPlaceholder('ملاحظة التحقق من استيفاء شروط السلامة').fill('Brakes replaced');
        const released = page.waitForResponse(r => new URL(r.url()).pathname.endsWith('/release') && r.request().method() === 'POST');
        await button('تأكيد الرفع').click();
        const response = await released;
        assert.equal(response.status(), 200);
        await page.getByText('تم الرفع', { exact: true }).waitFor();
        console.log(JSON.stringify({ body: response.request().postDataJSON(), receipt: await response.json() }));
      } else {
        throw new Error('Unknown Operator action');
      }
    } else if (role === 'merchant') {
      await openMerchantSection(page, 'الطلبات', storeName);
      const picker = page.getByTestId(`merchant-captain-picker-${orderId}`);
      if (action === 'automatic') {
        await picker.getByRole('button', { name: 'اختيار كابتن بثواني محدد' }).click();
        await picker.getByRole('button', { name: /كابتن #4/ }).waitFor();
        await picker.getByRole('button', { name: 'إغلاق اختيار الكابتن' }).click();
        const sent = page.waitForResponse(r => new URL(r.url()).pathname.endsWith('/reoffer-automatic') && r.request().method() === 'POST');
        await picker.getByRole('button', { name: 'العودة للتوزيع التلقائي' }).click();
        const response = await sent;
        assert.equal(response.status(), 200);
        console.log(JSON.stringify(await response.json()));
      } else {
        await page.route(u => u.pathname.endsWith('/bthwani-candidates'),
          route => route.fulfill({status: 503, json: {error: 'unavailable'}}), {times: 1});
        await picker.getByRole('button', { name: 'اختيار كابتن بثواني محدد' }).click();
        await picker.getByText('تعذّر تحميل قائمة كباتن بثواني المتاحين.', {exact: true}).waitFor();
        await picker.getByRole('button', { name: 'إعادة تحميل الكباتن' }).click();
        const candidate = picker.getByRole('button', { name: /كابتن #4/ });
        await candidate.click();
        await page.route(u => u.pathname.endsWith('/offer-captain'),
          route => route.fulfill({status: 409, json: {error: 'conflict'}}), {times: 1});
        await page.route(u => u.pathname.endsWith('/bthwani-candidates'),
          route => route.fulfill({status: 503, json: {error: 'unavailable'}}), {times: 1});
        await picker.getByRole('button', { name: 'تأكيد إرسال العرض' }).click();
        await picker.getByText('تعذّر تحميل قائمة كباتن بثواني المتاحين.', {exact: true}).waitFor();
        assert.equal(await picker.getByRole('button', { name: 'تأكيد إرسال العرض' }).count(), 0);
        await picker.getByRole('button', { name: 'إعادة تحميل الكباتن' }).click();
        await candidate.click();
        await page.route(u => u.pathname.endsWith('/offer-captain'),
          route => route.fulfill({status: 409, json: {error: 'conflict'}}), {times: 1});
        await picker.getByRole('button', { name: 'تأكيد إرسال العرض' }).click();
        await picker.getByText('تغيّرت حالة الطلب أو لم يعد الكابتن متاحًا. تم تحديث القائمة.', {exact: true}).waitFor();
        const sent = page.waitForResponse(r => new URL(r.url()).pathname.endsWith('/offer-captain') && r.request().method() === 'POST');
        await picker.getByRole('button', { name: 'تأكيد إرسال العرض' }).click();
        const response = await sent;
        assert.equal(response.status(), 200);
        console.log(JSON.stringify(await response.json()));
      }
    } else if (role === 'captain' && storeName === 'held') {
      await page.route(u => u.pathname === '/captain/vehicle/safety-holds',
        route => route.fulfill({status: 503, json: {error: 'unavailable'}}), {times: 1});
      await button('المركبة').click();
      await page.getByText('تعذّر تحميل حالة سلامة المركبة.', {exact: true}).waitFor();
      await button('إعادة المحاولة').click();
      await page.getByText('موقوفة بقرار سلامة', { exact: true }).waitFor();
      await page.getByText('السبب: Brake issue', { exact: true }).waitFor();
    } else if (role === 'captain') {
      await button('رفض العرض الموجّه').click();
      await button('تأكيد رفض العرض').waitFor();
      await button('رجوع').click();
      await button('رفض العرض الموجّه').click();
      const declined = page.waitForResponse(r => new URL(r.url()).pathname.endsWith('/delivery') && r.request().method() === 'POST');
      await button('تأكيد رفض العرض').click();
      const response = await declined;
      assert.equal(response.status(), 200);
      console.log(JSON.stringify(await response.json()));
    } else {
      throw new Error('Unknown role');
    }
    console.log(`PASS dispatch safety browser: ${role}`);
  } finally {
    try { await coverage.finishAll(); } finally { await browser.close(); }
  }
}
verify().catch(error => { console.error('Dispatch safety browser:', error.message); process.exitCode = 1; });
