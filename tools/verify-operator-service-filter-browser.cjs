const assert = require('node:assert/strict');
const { chromium, login, audit } = require('./browser-synthetic-session.cjs');

(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  try {
    const { page, origin } = await login(browser, 'operator');
    await page.goto(origin);
    await page.getByRole('button', { name: 'التسويق', exact: true }).click();
    await page.getByText('لافتات الواجهة', { exact: true }).first().click();
    const group = page.getByRole('group', { name: 'فلترة حسب الخدمة' });
    await audit(page, group);
    const labels = ['الكل', 'التسوق والتوصيل', 'نقل الركاب', 'السوق المفتوح', 'العروض والحجوزات'];
    for (const label of labels) {
      const button = group.getByRole('button', { name: label, exact: true });
      await button.click();
      assert.equal(await button.getAttribute('aria-pressed'), 'true');
      assert.equal(await group.locator('[aria-pressed="true"]').count(), 1);
    }
    await group.getByRole('button', { name: 'السوق المفتوح', exact: true }).click();
    await page.getByRole('button', { name: 'الكل', exact: true }).first().waitFor();
    await group.getByRole('button', { name: 'الكل', exact: true }).click();
    assert.equal(await page.getByRole('tab', { name: 'اللافتات العلوية' }).getAttribute('aria-selected'), 'true');
    const title = `لافتة سوق تجريبية ${Date.now()}`;
    await page.getByLabel('عنوان اللافتة').fill(title);
    await page.getByLabel('الوجهة', { exact: true }).click();
    await page.locator('.ant-select-item-option').getByText('السوق المفتوح', { exact: true }).click();
    await page.getByRole('button', { name: 'إنشاء مسودة' }).click();
    const dialog = page.getByRole('dialog');
    await dialog.waitFor();
    await dialog.getByRole('button', { name: 'إلغاء' }).click();
    await group.getByRole('button', { name: 'السوق المفتوح', exact: true }).click();
    await page.getByRole('row').filter({ hasText: title }).waitFor();
    await group.getByRole('button', { name: 'نقل الركاب', exact: true }).click();
    assert.equal(await page.getByRole('row').filter({ hasText: title }).count(), 0);
    await page.getByRole('button', { name: 'إدارة المنصة', exact: true }).click();
    await page.getByText('تصنيفات الصفحة الرئيسية', { exact: true }).first().click();
    await page.getByRole('button', { name: 'إضافة تصنيف', exact: true }).waitFor();
    const categories = page.getByRole('group', { name: 'فلترة حسب الخدمة' });
    await audit(page, categories);
    for (const label of ['التسوق والتوصيل', 'نقل الركاب', 'العروض والحجوزات', 'الكل']) {
      const button = categories.getByRole('button', { name: label, exact: true });
      await button.click();
      assert.equal(await button.getAttribute('aria-pressed'), 'true');
    }
    await page.goto(`${origin}/#/content-reels`);
    await page.getByText('قائمة ريلز الاكتشاف', { exact: true }).waitFor();
    const reelFilter = page.getByRole('group', { name: 'فلترة حسب الخدمة' });
    await audit(page, reelFilter);
    const reelsRead = page.waitForResponse(r => r.url().includes('/operator/content/reels') &&
      new URL(r.url()).searchParams.get('service') === 'reservations');
    await reelFilter.getByRole('button', { name: 'العروض والحجوزات', exact: true }).click();
    assert.equal((await reelsRead).status(), 200);
    await page.goto(`${origin}/#/support`);
    await page.getByText('حالات الدعم', { exact: true }).waitFor();
    const supportFilter = page.getByRole('group', { name: 'فلترة حسب الخدمة' });
    await audit(page, supportFilter);
    const supportRead = page.waitForResponse(r => r.url().includes('/operator/support/cases') &&
      new URL(r.url()).searchParams.get('service') === 'rides');
    await supportFilter.getByRole('button', { name: 'نقل الركاب', exact: true }).click();
    assert.equal((await supportRead).status(), 200);
    console.log('PASS banner, category, Reel and support service filters, Arabic RTL and accessibility');
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
