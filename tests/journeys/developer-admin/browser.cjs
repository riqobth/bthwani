const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openOperatorSection } = require('../_shared/operator-navigation.cjs');

(async () => {
  const [origin, [email, password]] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  try {
    const page = await browser.newPage({ viewport: { width: 1280, height: 900 } });
    page.setDefaultTimeout(15000);
    await serveFixtureRole(page, origin, 'operator');
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    await openOperatorSection(page, 'إدارة المطورين');
    await page.getByPlaceholder('نطاق المالك (مثال: tenant-a)').fill('tenant-a');
    await page.getByPlaceholder('orders:read, webhooks:manage').fill('orders:read');
    const credentials = url => new URL(url).pathname === '/operator/developer/credentials';
    let writes = 0;
    page.on('request', request => {
      if (credentials(request.url()) && request.method() === 'POST') writes++;
    });
    await page.route(credentials, async route => {
      if (route.request().method() !== 'POST') return route.continue();
      const response = await route.fetch();
      assert.equal(response.status(), 201);
      await route.abort();
    });
    await page.getByRole('button', { name: 'إنشاء مفتاح', exact: true }).click();
    await page.getByText('تعذر تأكيد نتيجة الإجراء', { exact: true }).waitFor();
    const create = page.getByRole('button', { name: 'إنشاء مفتاح', exact: true });
    assert.equal(await create.isDisabled(), true);
    await page.reload();
    await openOperatorSection(page, 'إدارة المطورين');
    await page.getByText('تعذر تأكيد نتيجة الإجراء', { exact: true }).waitFor();
    assert.equal(await create.isDisabled(), true);
    const reviewed = page.getByRole('button', { name: 'راجعت القائمة', exact: true });
    await reviewed.waitFor();
    assert.equal(await reviewed.isEnabled(), true);
    await page.getByRole('cell', { name: 'tenant-a', exact: true }).waitFor();
    await reviewed.click();
    assert.equal(writes, 1);
    const revoke = page.getByRole('button', { name: 'إلغاء', exact: true });
    let revocations = 0;
    await page.route(url => /^\/operator\/developer\/credentials\/\d+\/revoke$/.test(url.pathname), async route => {
      revocations++;
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      await route.abort();
    });
    await revoke.click();
    await page.locator('.ant-popconfirm:visible .ant-btn-primary').click();
    await page.getByText('تعذر تأكيد نتيجة الإجراء', { exact: true }).waitFor();
    await page.getByRole('cell', { name: 'revoked', exact: true }).waitFor();
    await page.getByRole('button', { name: 'راجعت القائمة', exact: true }).click();
    assert.equal(writes, 1);
    assert.equal(revocations, 1);
    console.log('PASS Operator lost creation response, readback and revocation');
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
