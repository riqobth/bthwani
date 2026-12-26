// Local synthetic Store location publishing and Operator readback.
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openMerchantSection } = require('../_shared/merchant-navigation.cjs');
const { openOperatorSection } = require('../_shared/operator-navigation.cjs');

async function main() {
  const [origin, merchantLogin, operatorLogin, id, name] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  try {
    const login = async (role, credentials) => {
      const page = await browser.newPage({ viewport: { width: 1100, height: 850 } });
      await serveFixtureRole(page, origin, role);
      await page.goto(origin);
      await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(credentials[0]);
      await page.getByLabel('كلمة المرور', { exact: true }).fill(credentials[1]);
      await page.getByRole('button', { name: 'دخول', exact: true }).click();
      return page;
    };
    const merchant = await login('merchant', merchantLogin);
    await openMerchantSection(merchant, 'إعدادات المتجر', name);
    await merchant.getByText('موقع المتجر في الاكتشاف', { exact: true }).waitFor();
    const lat = merchant.getByLabel('خط عرض المتجر');
    const lon = merchant.getByLabel('خط طول المتجر');
    await lat.fill('15.3');
    await lon.fill('44.2');
    await merchant.getByRole('button', { name: 'مراجعة نشر الموقع', exact: true }).click();
    const endpoint = origin + '/stores/' + id + '/discovery-location';
    await merchant.route(endpoint, async route => {
      if (route.request().method() !== 'PUT') return route.continue();
      assert.equal((await route.fetch()).status(), 200);
      return route.abort();
    }, { times: 1 });
    await merchant.getByRole('button', { name: 'تأكيد النشر للعامة', exact: true }).click();
    await merchant.getByText('تم التحقق من الحالة المنشورة.', { exact: true }).waitFor();
    const publicPoint = await merchant.request.get(origin + '/public/stores/' + id + '?includeDiscoveryLocation=true');
    assert.deepEqual((await publicPoint.json()).discoveryLocation, { latitude: 15.3, longitude: 44.2 });

    const operator = await login('operator', operatorLogin);
    await openOperatorSection(operator, 'اعتماد المتاجر');
    await operator.getByRole('button', { name: 'المتاجر المنشورة', exact: true }).click();
    await operator.getByLabel('البحث في المتاجر المنشورة').fill(String(id));
    const row = operator.getByRole('row').filter({ hasText: name });
    await row.getByRole('button', { name: 'مراجعة مظهر المتجر', exact: true }).click();
    const dialog = operator.getByRole('dialog');
    await dialog.getByText('النقطة العامة · 15.3, 44.2', { exact: true }).waitFor();
    await merchant.getByRole('button', { name: 'إزالة الموقع المنشور', exact: true }).click();
    await merchant.getByRole('button', { name: 'تأكيد الإزالة', exact: true }).click();
    await merchant.getByText('أُزيل الموقع المنشور.', { exact: true }).waitFor();
    await dialog.getByRole('button', { name: 'تحديث الموقع المنشور', exact: true }).click();
    await dialog.getByText('لا توجد نقطة عامة منشورة.', { exact: true }).waitFor();
    console.log('PASS Merchant location publication, uncertain response recovery and Operator readback');
  } finally { await browser.close(); }
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
