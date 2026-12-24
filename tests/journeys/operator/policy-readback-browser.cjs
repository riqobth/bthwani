const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openOperatorSection } = require('../_shared/operator-navigation.cjs');

const isRead = (path, response) =>
  new URL(response.url()).pathname === path && response.request().method() === 'GET' && response.status() === 200;

async function saveCommission(page, store, bps) {
  assert.equal(await page.locator('#commission-store-id').inputValue(), String(store));
  assert.equal(await page.locator('#commission-bps').inputValue(), '');
  await page.locator('#commission-bps').fill(String(bps));
  await page.getByRole('button', { name: 'حفظ العمولة', exact: true }).click();
  await page.getByText(`تم حفظ عمولة المتجر رقم ${store} (${bps} نقطة أساس).`, { exact: true }).waitFor();
}

(async () => {
  const [origin, [email, password], store, initialAllowed] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  try {
    const page = await browser.newPage({ viewport: { width: 1280, height: 800 } });
    page.setDefaultTimeout(12000);
    await serveFixtureRole(page, origin, 'operator');
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    await openOperatorSection(page, 'السياسات');
    await page.getByLabel('متجر العمولة').click();
    await page.getByText(`Policy Store · #${store}`, { exact: true }).click();
    await page.getByText('العمولة الحالية · 1.00%', { exact: true }).waitFor();
    await page.getByRole('button', { name: 'إدارة عمولة المتجر المحدد', exact: true }).click();
    await saveCommission(page, store, 250);

    const financeRead = page.waitForResponse(response => isRead('/operator/commissions', response));
    await openOperatorSection(page, 'السياسات');
    await financeRead;
    await page.getByText('العمولة الحالية · 2.50%', { exact: true }).waitFor();
    await page.getByRole('button', { name: 'إدارة تخصيص التاجر', exact: true }).click();
    const permission = page.getByRole('switch', { name: 'السماح للتاجر بتخصيص تطبيقه' });
    await permission.waitFor();
    assert.equal(await permission.getAttribute('aria-checked'), String(initialAllowed));
    await permission.click();
    await page.getByRole('button', { name: 'حفظ المسودة', exact: true }).click();
    await page.getByText('حُفظت المسودة.', { exact: true }).waitFor();
    await page.getByRole('button', { name: 'نشر المسودة', exact: true }).click();
    await page.getByText('نُشر المظهر.', { exact: true }).waitFor();

    const appearanceRead = page.waitForResponse(response => isRead('/operator/appearance/apps/merchant', response));
    await openOperatorSection(page, 'السياسات');
    await appearanceRead;
    await page.getByText(initialAllowed ? 'التخصيص موقوف' : 'التخصيص مسموح', { exact: true }).waitFor();

    await Promise.all([
      page.waitForResponse(response => isRead('/operator/commissions', response)),
      page.evaluate(() => window.dispatchEvent(new Event('focus'))),
    ]);
    await Promise.all([
      page.waitForResponse(response => isRead('/operator/appearance/apps/merchant', response)),
      page.evaluate(() => document.dispatchEvent(new Event('visibilitychange'))),
    ]);

    // Hold an older owner response across navigation and a newer write.
    let release;
    let captured;
    const gate = new Promise(resolve => { release = resolve; });
    const received = new Promise(resolve => { captured = resolve; });
    await page.route(url => url.pathname === '/operator/commissions', async route => {
      const response = await route.fetch();
      captured();
      await gate;
      await route.fulfill({ response });
    }, { times: 1 });
    try {
      await page.getByRole('button', { name: 'تحديث السياسات', exact: true }).click();
      await received;
      await openOperatorSection(page, 'دفتر الأستاذ');
      await page.locator('#commission-store-id').fill(String(store));
      await saveCommission(page, store, 300);
      const latestRead = page.waitForResponse(response => isRead('/operator/commissions', response));
      await openOperatorSection(page, 'السياسات');
      await latestRead;
      await page.getByText('العمولة الحالية · 3.00%', { exact: true }).waitFor();
      const oldRead = page.waitForResponse(response => isRead('/operator/commissions', response));
      release();
      await (await oldRead).finished();
      await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
      await page.getByText('العمولة الحالية · 3.00%', { exact: true }).waitFor();
      assert.equal(await page.getByText('العمولة الحالية · 2.50%', { exact: true }).count(), 0);
    } finally {
      release();
    }

    await page.route(url => url.pathname === '/operator/commissions',
      route => route.fulfill({ status: 503, json: { code: 'unavailable' } }), { times: 1 });
    await page.getByRole('button', { name: 'تحديث السياسات', exact: true }).click();
    await page.getByText('تعذر تحميل القيمة الحالية. حدّث القائمة للمحاولة مجددًا.', { exact: true }).waitFor();
    assert.equal(await page.getByText('العمولة الحالية · 3.00%', { exact: true }).count(), 0);
    await page.getByText(initialAllowed ? 'التخصيص موقوف' : 'التخصيص مسموح', { exact: true }).waitFor();
    await page.getByRole('button', { name: 'تحديث السياسات', exact: true }).click();
    await page.getByText('العمولة الحالية · 3.00%', { exact: true }).waitFor();
    console.log('PASS policy handoffs, delayed responses, independent recovery');
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
