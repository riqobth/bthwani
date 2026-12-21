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
      await button('إدارة الإيقافات').click();
      if (storeName === 'place') {
        await button('فرض إيقاف سلامة').click();
        await page.getByRole('dialog').getByRole('combobox').click();
        await page.getByText(/كابتن #5 — Honda/).click();
        await page.getByPlaceholder('سبب الإيقاف (مثال: عطل في المكابح)').fill('Brake issue');
        await page.getByPlaceholder('شروط إعادة التفعيل المطلوبة').fill('Replace brake pads');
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
        await picker.getByRole('button', { name: 'اختيار كابتن بثواني محدد' }).click();
        const candidate = picker.getByRole('button', { name: /كابتن #4/ });
        await candidate.click();
        const sent = page.waitForResponse(r => new URL(r.url()).pathname.endsWith('/offer-captain') && r.request().method() === 'POST');
        await picker.getByRole('button', { name: 'تأكيد إرسال العرض' }).click();
        const response = await sent;
        assert.equal(response.status(), 200);
        console.log(JSON.stringify(await response.json()));
      }
    } else if (role === 'captain' && storeName === 'held') {
      await button('المركبة').click();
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
