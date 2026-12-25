const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openOperatorSection } = require('../_shared/operator-navigation.cjs');

async function verify() {
  const [origin, captain, operator, vehicleId] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  const coverage=new BrowserCoverage();
  const open = async (role, credentials) => {
    const page = await browser.newPage({
      viewport: role === 'captain' ? { width: 390, height: 850 } : { width: 1280, height: 850 },
    });
    await serveFixtureRole(page, origin, role);
    await coverage.start(page,role,origin);
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(credentials[0]);
    await page.getByLabel('كلمة المرور', { exact: true }).fill(credentials[1]);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    return page;
  };
  const button = (scope, name) => scope.getByRole('button', { name, exact: true });

  try {
    // 1. Operator: publish policies for store, ride, parcel; verify document; place/release hold; activate gate.
    const op = await open('operator', operator);
    await openOperatorSection(op, 'الأسطول والمركبات');
    const panel = op.getByTestId('operator-vehicle-assignment');
    await panel.waitFor();
    await panel.getByText('البوابة غير مفعّلة', { exact: true }).waitFor();

    // Verify submitted document
    await panel.getByText('REG-ASSIGN-001', { exact: true }).waitFor();
    const docReview = op.waitForResponse(
      r => /\/operator\/fleet\/assignment-documents\/\d+\/review$/.test(new URL(r.url()).pathname) && r.request().method() === 'POST',
    );
    await panel.getByRole('button', { name: 'قبول', exact: true }).first().click();
    assert.equal((await docReview).status(), 200);
    await panel.getByText('verified', { exact: true }).waitFor();

    // Publish each explicitly reviewed policy, including shopping.
    for (const [svc, label] of [['store', 'توصيل المتاجر'], ['ride', 'الرحلات'], ['parcel', 'الطرود'], ['shopping', 'التسوق العالمي']]) {
      if (svc !== 'store') {
        await panel.getByRole('combobox').first().click();
        await op.locator('.ant-select-item-option').filter({ hasText: label }).click();
      }
      const publish = button(panel, 'نشر إصدار جديد');
      assert.equal(await publish.isDisabled(), true, 'unpublished policy requires review');
      await panel.getByRole('checkbox', { name: 'سيارة', exact: true }).first().check();
      if (svc === 'store' || svc === 'shopping') {
        await panel.getByRole('checkbox', { name: 'تسجيل المركبة', exact: true }).check();
      }
      await panel.getByPlaceholder('المنطقة الزمنية مثل Asia/Aden').fill('UTC');
      const reviewed = panel.getByRole('checkbox', { name: 'راجعت أنواع المركبات والمستندات وشروط صلاحيتها' });
      await reviewed.check();
      await panel.getByPlaceholder('المنطقة الزمنية مثل Asia/Aden').fill('Asia/Aden');
      assert.equal(await publish.isDisabled(), true, 'editing invalidates review');
      await reviewed.check();
      let policy;
      if (svc === 'shopping') {
        let completed;
        const committed = new Promise(resolve => { completed = resolve; });
        await op.route('**/operator/fleet/vehicle-service-policies/shopping', async route => {
          policy = route.request().postDataJSON().policy;
          const response = await route.fetch();
          assert.equal(response.status(), 200);
          await route.abort('failed');
          completed();
        }, { times: 1 });
        await publish.click();
        await committed;
        await panel.getByText('تغير إصدار السياسة. راجع السياسة الحالية قبل نشر إصدار آخر.', { exact: true }).waitFor();
      } else {
        const pub = op.waitForResponse(
          r => new URL(r.url()).pathname === `/operator/fleet/vehicle-service-policies/${svc}` && r.request().method() === 'PUT',
        );
        await publish.click();
        const published = await pub;
        assert.equal(published.status(), 200);
        policy = published.request().postDataJSON().policy;
      }
      assert.deepEqual(policy.vehicleTypes, ['car']);
      assert.equal(policy.timeZone, 'Asia/Aden');
      assert.deepEqual(policy.documents, svc === 'store' || svc === 'shopping'
        ? [{ type: 'vehicle_registration', expiry: 'inclusive' }] : []);
      await panel.getByText(`${label}: v1`, { exact: true }).waitFor();
    }

    // Place safety hold
    await panel.getByPlaceholder('معرّف المركبة').first().fill(String(vehicleId));
    const holdLookup = op.waitForResponse(
      r => new URL(r.url()).pathname === `/operator/fleet/registered-vehicle-holds/${vehicleId}` && r.request().method() === 'GET',
    );
    await button(panel, 'عرض الإيقافات').click();
    assert.equal((await holdLookup).status(), 200);
    await panel.getByPlaceholder('إصدار الهوية').first().fill('1');
    await panel.getByPlaceholder('سبب الإيقاف').fill('فحص فرامل دوري');
    await panel.getByPlaceholder('شروط الإرجاع').fill('تقرير ميكانيكي معتمد');
    const placeRes = op.waitForResponse(
      r => new URL(r.url()).pathname === '/operator/fleet/registered-vehicle-holds' && r.request().method() === 'POST',
    );
    await button(panel, 'وضع إيقاف').click();
    assert.equal((await placeRes).status(), 200);
    await panel.getByText('فحص فرامل دوري', { exact: false }).waitFor();

    // Release safety hold
    await panel.getByPlaceholder('ملاحظة الإفراج (تُستخدم عند فك إيقاف نشط)').fill('تم الفحص بنجاح');
    const relRes = op.waitForResponse(
      r => /\/operator\/fleet\/registered-vehicle-holds\/\d+\/release$/.test(new URL(r.url()).pathname) && r.request().method() === 'POST',
    );
    await button(panel, 'الإفراج').click();
    assert.equal((await relRes).status(), 200);
    await panel.getByText('تم الإفراج عن إيقاف السلامة.', { exact: true }).waitFor();

    // Activate gate
    const actRes = op.waitForResponse(
      r => new URL(r.url()).pathname === '/operator/fleet/vehicle-assignment/activation' && r.request().method() === 'POST',
    );
    await button(panel, 'تفعيل البوابة').click();
    assert.equal((await actRes).status(), 200);
    await panel.getByText('البوابة مفعّلة', { exact: true }).waitFor();

    // 2. Captain: inspect active gate, verified document, released hold, policies, and denied-read clearing.
    const cap = await open('captain', captain);
    await button(cap, 'المزيد').click();
    await button(cap, 'المركبة').click();
    const capPanel = cap.getByTestId('captain-vehicle-assignment');
    await capPanel.waitFor();
    await capPanel.getByText('بوابة التعيين مفعّلة', { exact: true }).waitFor();
    await capPanel.getByText('REG-ASSIGN-001', { exact: false }).waitFor();
    await capPanel.getByText('موثّق', { exact: true }).waitFor();
    await capPanel.getByText('فحص فرامل دوري', { exact: false }).waitFor();
    await capPanel.getByText('توصيل المتاجر: إصدار 1', { exact: true }).waitFor();
    await capPanel.getByText('الرحلات: إصدار 1', { exact: true }).waitFor();
    await capPanel.getByText('الطرود: إصدار 1', { exact: true }).waitFor();
    await capPanel.getByText('التسوق العالمي: إصدار 1', { exact: true }).waitFor();

    // Denied read clears private assignment context
    await cap.route(u => u.pathname === '/captain/vehicle-assignment-context', route => route.fulfill({ status: 403, json: { error: 'forbidden' } }), { times: 1 });
    await button(capPanel, 'تحديث').click();
    await capPanel.getByText('تعذّر تحميل سياق تعيين المركبة ومستنداته.', { exact: true }).waitFor();
    assert.equal(await capPanel.getByText('REG-ASSIGN-001', { exact: false }).count(), 0, 'denied read clears private assignment documents');
    await button(capPanel, 'تحديث').click();
    await capPanel.getByText('REG-ASSIGN-001', { exact: false }).waitFor();

    console.log(JSON.stringify({ vehicleId, activated: true }));
    console.log('PASS vehicle assignment browser qualification');
  } finally {
    try{await coverage.finishAll();}finally{await browser.close();};
  }
}

verify().catch(error => {
  console.error('Vehicle assignment browser:', error.message);
  process.exitCode = 1;
});
