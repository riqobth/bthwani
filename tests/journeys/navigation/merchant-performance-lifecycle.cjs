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
    const panel = page.getByTestId('merchant-store-performance');
    const path = `/stores/${storeId}/performance`;
    const responseFor = days => response => {
      const url = new URL(response.url());
      return url.pathname === path && url.searchParams.get('days') === String(days) &&
        response.request().method() === 'GET';
    };
    await panel.getByText('إجمالي الطلبات 0', { exact: true }).waitFor();
    const automatic = page.waitForResponse(responseFor(7), { timeout: 40000 });
    console.log('READY');
    assert.equal((await lines.next()).value, 'CHANGED');
    const updated = await automatic;
    assert.equal(updated.status(), 200);
    assert.equal((await updated.json()).counts.completed, 1);
    await panel.getByText('إجمالي الطلبات 1', { exact: true }).waitFor();

    // An older period response cannot replace the newly selected period.
    let release, captured;
    const gate = new Promise(resolve => { release = resolve; });
    const received = new Promise(resolve => { captured = resolve; });
    await page.route(url => url.pathname === path && url.searchParams.get('days') === '7', async route => {
      const response = await route.fetch();
      captured();
      await gate;
      await route.fulfill({ response });
    }, { times: 1 });
    try {
      await panel.getByRole('button', { name: 'تحديث أداء المتجر', exact: true }).click();
      await received;
      const next = page.waitForResponse(responseFor(30));
      await panel.getByRole('button', { name: 'آخر 30 يومًا', exact: true }).click();
      assert.equal((await next).status(), 200);
      await panel.getByText('إجمالي الطلبات 1', { exact: true }).waitFor();
      const previous = page.waitForResponse(responseFor(7));
      release();
      await (await previous).finished();
      await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
      assert.equal(await panel.getByRole('button', { name: 'آخر 30 يومًا', exact: true }).getAttribute('aria-pressed'), 'true');
      await panel.getByText('إجمالي الطلبات 1', { exact: true }).waitFor();
    } finally {
      release();
    }

    console.log('REVOKE');
    assert.equal((await lines.next()).value, 'REVOKED');
    const denied = page.waitForResponse(responseFor(30));
    await panel.getByRole('button', { name: 'تحديث أداء المتجر', exact: true }).click();
    assert.equal((await denied).status(), 404);
    await panel.getByText('تعذّرت قراءة أداء المتجر.', { exact: true }).waitFor();
    assert.equal(await panel.getByText('إجمالي الطلبات 1', { exact: true }).count(), 0);

    console.log('RESTORE');
    assert.equal((await lines.next()).value, 'RESTORED');
    const recovered = page.waitForResponse(responseFor(30));
    await panel.getByRole('button', { name: 'تحديث أداء المتجر', exact: true }).click();
    assert.equal((await recovered).status(), 200);
    await panel.getByText('إجمالي الطلبات 1', { exact: true }).waitFor();
    console.log('PASS automatic refresh, old response, revoked grant and retry');
  } finally {
    input.close();
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
