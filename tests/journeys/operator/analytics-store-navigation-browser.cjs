const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openOperatorSection } = require('../_shared/operator-navigation.cjs');

(async () => {
  const [origin, [email, password], stores] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  try {
    const page = await browser.newPage({ viewport: { width: 1280, height: 800 } });
    await serveFixtureRole(page, origin, 'operator');
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    await openOperatorSection(page, 'التحليلات');
    for (const store of stores) {
      const row = page.getByRole('row').filter({ hasText: store.name });
      await row.waitFor();
      const response = page.waitForResponse(r => {
        const url = new URL(r.url());
        return url.pathname === '/operator/orders/monitor' && url.searchParams.get('storeId') === String(store.id);
      });
      await row.getByRole('button', { name: 'عرض الطلبات المكتملة', exact: true }).click();
      const result = await response;
      const query = new URL(result.url()).searchParams;
      assert.equal(result.status(), 200);
      assert.equal(query.get('status'), 'completed');
      assert.equal(query.has('orderId'), false);
      const body = await result.json();
      assert.deepEqual(body.items.map(item => item.id).sort(), [...store.orders].sort());
      assert.ok(body.items.every(item => item.storeId === store.id && item.status === 'completed'));
      for (const id of store.orders) {
        await page.getByRole('row').filter({ has: page.getByRole('cell', { name: `#${id}`, exact: true }) }).waitFor();
      }
      await page.goBack();
      await page.getByText('أعلى المتاجر نشاطًا', { exact: true }).waitFor();
    }
    console.log('PASS ranked Stores open exact completed orders across periods');
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
