const assert = require('node:assert/strict');
const fs = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openMerchantSettings } = require('../_shared/merchant-navigation.cjs');

(async () => {
  const [origin, id, name, login] = JSON.parse(fs.readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  try {
    const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
    await page.goto(`${origin}/store/${id}?campaign=123`);
    await page.getByText('المنتجات المتاحة', { exact: true }).waitFor();
    await page.locator('meta[name=robots][content="index,follow"]').waitFor({ state: 'attached' });
    assert.equal(await page.locator('[data-bthwani-store-head], [data-bthwani-store-title]').count(), 0);
    assert.equal(await page.locator('link[rel=canonical]').count(), 1);
    assert.equal(await page.locator('link[rel=canonical]').getAttribute('href'), `${origin}/store/${id}`);
    assert.equal(await page.locator('meta[name=robots]').count(), 1);
    assert.equal(await page.title(), `${name} | بثواني`);
    await page.getByRole('button', { name: 'كل المتاجر', exact: true }).click();
    await page.locator('link[rel=canonical]').waitFor({ state: 'detached' });
    assert.equal(await page.title(), 'BTHWANI Customer');

    const merchant = await browser.newPage({ viewport: { width: 1100, height: 850 } });
    await serveFixtureRole(merchant, origin, 'merchant');
    await merchant.goto(origin);
    await merchant.getByLabel('البريد الإلكتروني', { exact: true }).fill(login[0]);
    await merchant.getByLabel('كلمة المرور', { exact: true }).fill(login[1]);
    await merchant.getByText('دخول', { exact: true }).click();
    await openMerchantSettings(merchant, 'بيانات المتجر', name);
    const search = merchant.getByRole('switch', { name: 'السماح بفهرسة المتجر في محركات البحث', exact: true });
    const market = merchant.getByRole('switch', { name: 'إظهار متجري في سوق بثواني', exact: true });
    await search.waitFor();
    assert.equal(await search.isChecked(), true);
    const update = () => merchant.waitForResponse(r => r.url() === `${origin}/stores/${id}/search-indexing` && r.request().method() === 'PUT');
    let response = update(); await search.click(); assert.equal((await response).status(), 200);
    assert.equal(await market.isChecked(), true);
    assert.equal((await page.request.get(`${origin}/store/${id}`)).headers()['x-robots-tag'], 'noindex,follow');
    response = update(); await search.click(); assert.equal((await response).status(), 200);
    assert.equal((await page.request.get(`${origin}/store/${id}`)).headers()['x-robots-tag'], 'index,follow');
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
