const assert = require('node:assert/strict');
const { createInterface } = require('node:readline');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openMerchantSection } = require('../_shared/merchant-navigation.cjs');

(async () => {
  const input = createInterface({ input: process.stdin });
  const lines = input[Symbol.asyncIterator]();
  const [origin, email, password, storeName, storeId, firstItem] = JSON.parse((await lines.next()).value);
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
    const review = page.getByTestId('merchant-stock-review');
    await review.getByText('مخزون 1 عروض منخفض حسب آخر قراءة.', { exact: true }).waitFor();

    let release, captured;
    const gate = new Promise(resolve => { release = resolve; });
    const received = new Promise(resolve => { captured = resolve; });
    await page.route(url => url.pathname === `/stores/${storeId}/items`, async route => {
      const response = await route.fetch();
      captured();
      await gate;
      await route.fulfill({ response });
    }, { times: 1 });
    try {
      await review.getByRole('button', { name: 'تحديث إشارات المخزون', exact: true }).click();
      await received;
      console.log('READY');
      assert.equal((await lines.next()).value, 'CHANGED');
      await openMerchantSection(page, 'المنتجات والمخزون', storeName);
      await openMerchantSection(page, 'نظرة عامة', storeName);
      await review.getByText('مخزون 2 عروض منخفض حسب آخر قراءة.', { exact: true }).waitFor();
      const previous = page.waitForResponse(r => new URL(r.url()).pathname === `/stores/${storeId}/items`);
      release();
      await (await previous).finished();
      await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
      await review.getByText('مخزون 2 عروض منخفض حسب آخر قراءة.', { exact: true }).waitFor();
    } finally {
      release();
    }

    await page.route(url => url.pathname === `/stores/${storeId}/items`,
      route => route.fulfill({ status: 503, json: { error: 'unavailable' } }), { times: 1 });
    await review.getByRole('button', { name: 'عرض الأصناف منخفضة المخزون', exact: true }).click();
    await page.getByText('تعذر تحديث الكتالوج. أعد المحاولة قبل فتح المخزون.', { exact: true }).waitFor();
    await review.getByText('مخزون 2 عروض منخفض حسب آخر قراءة.', { exact: true }).waitFor();
    console.log('HANDOFF');
    const thirdItem = Number((await lines.next()).value);
    assert.ok(Number.isSafeInteger(thirdItem) && thirdItem > firstItem);
    const current = page.waitForResponse(r => new URL(r.url()).pathname === `/stores/${storeId}/items`);
    await review.getByRole('button', { name: 'عرض الأصناف منخفضة المخزون', exact: true }).click();
    assert.equal((await current).status(), 200);
    await page.getByTestId('catalog-offer-' + thirdItem).waitFor();
    await page.getByTestId('catalog-offer-' + firstItem).waitFor();
    await openMerchantSection(page, 'نظرة عامة', storeName);
    const stockRead = page.waitForResponse(r =>
      new URL(r.url()).pathname === `/stores/${storeId}/items/${firstItem}/stock`);
    await page.getByTestId('performance-top-item-0')
      .getByRole('button', { name: 'عرض المخزون الحالي', exact: true }).click();
    assert.equal((await stockRead).status(), 200);
    await page.getByText('تفاصيل المخزون', { exact: true }).waitFor();
    await openMerchantSection(page, 'نظرة عامة', storeName);
    await review.getByText('مخزون 3 عروض منخفض حسب آخر قراءة.', { exact: true }).waitFor();
    console.log('REVOKE');
    assert.equal((await lines.next()).value, 'REVOKED');
    const denied = page.waitForResponse(r => new URL(r.url()).pathname === `/stores/${storeId}/items`);
    await review.getByRole('button', { name: 'تحديث إشارات المخزون', exact: true }).click();
    assert.equal((await denied).status(), 404);
    await review.getByText('تعذّر قراءة إشارات المخزون الحالية.', { exact: true }).waitFor();
    assert.equal(await review.getByText('مخزون 3 عروض منخفض حسب آخر قراءة.', { exact: true }).count(), 0);
    await openMerchantSection(page, 'المنتجات والمخزون', storeName);
    await page.getByText('تعذّر تحديث المنتجات والمخزون.', { exact: true }).waitFor();
    assert.equal(await page.getByTestId('catalog-offer-' + firstItem).count(), 0);
    console.log('RESTORE');
    assert.equal((await lines.next()).value, 'RESTORED');
    await page.getByRole('button', { name: 'تحديث المنتجات والمخزون', exact: true }).click();
    await page.getByTestId('catalog-offer-' + firstItem).waitFor();
    console.log('PASS stock review reentry, obsolete read, current handoff and revoked access recovery');
  } finally {
    input.close();
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
