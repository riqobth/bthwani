const assert = require('node:assert/strict');
const { createInterface } = require('node:readline');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openMerchantSection } = require('../_shared/merchant-navigation.cjs');

(async () => {
  const input = createInterface({ input: process.stdin });
  const lines = input[Symbol.asyncIterator]();
  const [origin, email, password, storeName, storeId] = JSON.parse((await lines.next()).value);
  const browser = await launchBrowser();
  try {
    const page = await browser.newPage({ viewport: { width: 1200, height: 850 } });
    page.setDefaultTimeout(12000);
    await serveFixtureRole(page, origin, 'merchant');
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    await openMerchantSection(page, 'نظرة عامة', storeName);
    const intake = page.getByTestId('merchant-intake-status');
    const ready = intake.getByText('تسمح إعدادات الاستقبال الحالية بطلبات جديدة.', { exact: true });
    const paused = intake.getByText('استقبال الطلبات متوقف.', { exact: true });
    const refresh = intake.getByRole('button', { name: 'تحديث حالة الاستقبال', exact: true });
    const matches = url => url.pathname === `/stores/${storeId}/availability`;
    await ready.waitFor();
    await intake.getByText('لا توجد عروض مفعّلة في الكتالوج حسب آخر قراءة.', { exact: true }).waitFor();
    console.log('ADD_OFFER');
    const offer = Number((await lines.next()).value);
    assert.ok(Number.isSafeInteger(offer));
    await intake.getByRole('button', { name: 'إدارة العروض', exact: true }).click();
    await page.getByTestId('catalog-offer-' + offer).waitFor();
    await openMerchantSection(page, 'نظرة عامة', storeName);
    await ready.waitFor();
    assert.equal(await intake.getByText('لا توجد عروض مفعّلة في الكتالوج حسب آخر قراءة.', { exact: true }).count(), 0);

    let release, captured;
    const gate = new Promise(resolve => { release = resolve; });
    const received = new Promise(resolve => { captured = resolve; });
    await page.route(matches, async route => {
      const response = await route.fetch();
      captured();
      await gate;
      await route.fulfill({ response });
    }, { times: 1 });
    try {
      await refresh.click();
      await received;
      console.log('PAUSE');
      assert.equal((await lines.next()).value, 'PAUSED');
      await openMerchantSection(page, 'المنتجات والمخزون', storeName);
      await openMerchantSection(page, 'نظرة عامة', storeName);
      await paused.waitFor();
      const old = page.waitForResponse(r => matches(new URL(r.url())));
      release();
      await (await old).finished();
      await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
      await paused.waitFor();
      assert.equal(await ready.count(), 0);
    } finally {
      release();
    }

    await page.route(matches, route => route.fulfill({ status: 503, json: { error: 'unavailable' } }), { times: 1 });
    await refresh.click();
    await intake.getByText('تعذّر التحقق من إعدادات الاستقبال. حدّث الحالة للمحاولة مجددًا.', { exact: true }).waitFor();
    assert.equal(await paused.count(), 0);
    await refresh.click();
    await paused.waitFor();
    await page.route(matches, route => route.fulfill({ status: 503, json: { error: 'unavailable' } }), { times: 1 });
    await intake.getByRole('button', { name: 'إعداد استقبال الطلبات', exact: true }).click();
    await page.getByText('تعذّر تحديث حالة استقبال الطلبات. أعد المحاولة.', { exact: true }).waitFor();
    await paused.waitFor();
    console.log('REVOKE');
    assert.equal((await lines.next()).value, 'REVOKED');
    await intake.getByRole('button', { name: 'إعداد استقبال الطلبات', exact: true }).click();
    await intake.getByText('تعذّر التحقق من إعدادات الاستقبال. حدّث الحالة للمحاولة مجددًا.', { exact: true }).waitFor();
    assert.equal(await paused.count(), 0);
    console.log('RESTORE');
    assert.equal((await lines.next()).value, 'RESTORED');
    await refresh.click();
    await paused.waitFor();
    await intake.getByRole('button', { name: 'إعداد استقبال الطلبات', exact: true }).click();
    await page.getByRole('button', { name: 'فتح استقبال الطلبات', exact: true }).click();
    await page.getByText('تم فتح استقبال الطلبات.', { exact: true }).waitFor();
    await openMerchantSection(page, 'نظرة عامة', storeName);
    await ready.waitFor();

    console.log('PAUSE_AGAIN');
    assert.equal((await lines.next()).value, 'PAUSED_AGAIN');
    await paused.waitFor({ timeout: 40000 });
    await intake.getByText('إيقاف تجريبي ثانٍ', { exact: true }).waitFor();
    await intake.getByText('لا توجد عروض مفعّلة في الكتالوج حسب آخر قراءة.', { exact: true }).waitFor({ timeout: 40000 });
    console.log('PASS current intake on reentry, failed read, repair and scheduled revalidation');
  } finally {
    input.close();
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
