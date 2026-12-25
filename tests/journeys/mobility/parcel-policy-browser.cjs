const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openOperatorSection } = require('../_shared/operator-navigation.cjs');
const { default: AxeBuilder } = require('@axe-core/playwright');

async function accessibility(page, selector) {
  // Avoid measuring contrast while a modal is still fading in.
  await page.waitForFunction(() => document.getAnimations().every(animation =>
    !Number.isFinite(animation.effect?.getComputedTiming().endTime) || animation.playState === 'finished'
  ), undefined, { timeout: 5000 });
  const result = await new AxeBuilder({ page }).include(selector)
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
  assert.deepEqual(result.violations.map(v => ({
    id: v.id, nodes: v.nodes.map(n => ({ target: n.target, html: n.html, summary: n.failureSummary })),
  })), []);
}
async function screenshot(page, name) {
  if (process.env.BTHWANI_PARCEL_SCREENSHOTS)
    await page.screenshot({ path: process.env.BTHWANI_PARCEL_SCREENSHOTS + '/' + name + '.png' });
}

// The owner supplies a disposable area and an admitted, available Captain.
(async () => {
  const [origin, customer, operator, area] = JSON.parse(readFileSync(0, 'utf8'));
  assert.match(origin, /^http:\/\/127\.0\.0\.1:[0-9]+$/);
  const browser = await launchBrowser();
  const coverage=new BrowserCoverage();
  try {
    const login = async (role, credentials, route) => {
      const context = await browser.newContext({ viewport: { width: role === 'operator' ? 1280 : 390, height: 850 } });
      const page = await context.newPage();
      await serveFixtureRole(page, origin, role);
      await coverage.start(page,role,origin);
      await page.goto(origin + route);
      await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(credentials[0]);
      await page.getByLabel('كلمة المرور', { exact: true }).fill(credentials[1]);
      await page.getByRole('button', { name: 'دخول', exact: true }).click();
      return page;
    };
    const op = await login('operator', operator, '/');
    const buyer = await login('customer', customer, '/?account=1');
    const api = (page) => page.context().request;
    const write = async (page, path, data, method = 'POST') => {
      const response = await api(page)[method.toLowerCase()](origin + path, { headers: { Origin: origin }, data });
      assert.equal(response.status(), 200, path + ': ' + await response.text());
      return response.json();
    };
    await openOperatorSection(op, 'السياسات');
    await op.getByRole('button', { name: 'إنشاء إصدار سياسة', exact: true }).click();
    await op.getByRole('checkbox', { name: 'وثائق', exact: true }).check();
    await op.getByRole('checkbox', { name: 'صغير', exact: true }).check();
    await op.getByRole('checkbox', { name: 'رفض المستلم', exact: true }).check();
    await op.getByLabel('الوزن الأقصى بالكيلوجرام', { exact: true }).fill('١');
    await op.getByRole('button', { name: 'مراجعة الإصدار', exact: true }).click();
    await accessibility(op, '[role="dialog"]');
    await screenshot(op, 'operator-parcel-policy-review');
    const policyPath = '/operator/logistics/parcel-policy';
    const attempts = [];
    let published;
    await op.route(u => u.pathname === policyPath, async route => {
      if (route.request().method() !== 'POST') return route.continue();
      attempts.push(route.request().postDataJSON());
      if (attempts.length !== 1) return route.continue();
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      published = await response.json();
      await route.abort();
    });
    await op.getByRole('button', { name: 'تأكيد الاعتماد', exact: true }).click();
    await op.getByText(/لم تتأكد نتيجة الاعتماد/).waitFor();
    await coverage.checkpoint(op);await op.reload();
    await openOperatorSection(op, 'السياسات');
    await op.getByRole('button', { name: 'استعادة الطلب', exact: true }).click();
    await op.getByRole('button', { name: 'إعادة إرسال الطلب نفسه', exact: true }).click();
    await op.getByText('تم اعتماد إصدار سياسة الطرود رقم ' + published.version + '.', { exact: true }).waitFor();
    assert.deepEqual(attempts[0], attempts[1]);
    console.log('PASS Operator publishes and recovers the exact parcel policy after reload');

    await buyer.getByRole('button', { name: 'خدمة الطرود', exact: true }).click();
    await buyer.getByRole('button', { name: 'مستندات', exact: true }).waitFor();
    await accessibility(buyer, '[data-testid="customer-parcels-panel"]');
    await screenshot(buyer, 'customer-parcel-policy');
    assert.equal(await buyer.getByRole('button', { name: 'أطعمة', exact: true }).count(), 0);
    assert.equal(await buyer.getByRole('button', { name: 'كبير', exact: true }).count(), 0);
    const areas = buyer.getByRole('button', { name: area, exact: true });
    await areas.nth(0).click();
    await areas.nth(1).click();
    for (const [label, value] of [
      ['عنوان الاستلام', 'شارع استلام السياسة'], ['عنوان التسليم', 'شارع تسليم السياسة'],
      ['اسم المستلم', 'مستلم السياسة'], ['وصف الطرد', 'طرد سياسة ' + randomUUID()],
      ['خط عرض الاستلام', '15.3'], ['خط طول الاستلام', '44.2'],
      ['خط عرض التسليم', '15.4'], ['خط طول التسليم', '44.3'],
    ]) await buyer.getByLabel(label, { exact: true }).fill(value);
    await buyer.getByRole('button', { name: 'مستندات', exact: true }).click();
    await buyer.getByRole('button', { name: 'صغير', exact: true }).click();
    await buyer.getByLabel('الوزن بالكيلوجرام', { exact: true }).fill('1.001');
    await buyer.getByRole('button', { name: 'إرسال طلب الطرد', exact: true }).click();
    await buyer.getByText('اختر النوع والحجم المسموحين وأدخل وزنًا ضمن الحد المحدد.', { exact: true }).waitFor();
    await buyer.getByLabel('الوزن بالكيلوجرام', { exact: true }).fill('0.9');
    const creating = buyer.waitForResponse(r => new URL(r.url()).pathname === '/logistics/parcels' && r.request().method() === 'POST');
    await buyer.getByRole('button', { name: 'إرسال طلب الطرد', exact: true }).click();
    const created = await creating;
    assert.equal(created.status(), 201);
    let parcel = await created.json();
    assert.equal(parcel.parcelPolicyVersion, published.version);
    assert.deepEqual(parcel.parcelPolicyReturnReasons, ['recipient_refused']);
    await buyer.getByText('طرد #' + parcel.id, { exact: true }).waitFor();
    // A newer policy must leave this request's original return authority intact.
    await write(op, policyPath, {
      requestId: randomUUID(), expectedVersion: published.version, allowedItemTypes: ['electronics'],
      allowedSizeClasses: ['large'], maxWeightGrams: 2000, returnReasons: ['damaged'],
    });
    parcel = await write(op, '/operator/logistics/parcels/' + parcel.id + '/status', {
      revision: parcel.revision, status: 'quoted', quoteMinor: 1000, quoteCurrency: 'YER', operatorNote: '',
    });
    parcel = await write(buyer, '/logistics/parcels/' + parcel.id + '/approve-quote', { revision: parcel.revision });
    const captain = await login('captain', operator, '/?page=parcels');
    const panel = captain.getByTestId('captain-parcel-' + parcel.id);
    for (const action of ['قبول الطرد', 'تأكيد الاستلام']) {
      const response = captain.waitForResponse(r => new URL(r.url()).pathname === '/captain/parcels/' + parcel.id + '/transition');
      await panel.getByRole('button', { name: action, exact: true }).click();
      const r = await response;
      assert.equal(r.status(), 200);
      parcel = await r.json();
    }
    const report = async reason => {
      await panel.getByRole('button', { name: 'تعذّر التسليم', exact: true }).click();
      await panel.getByRole('button', { name: reason, exact: true }).click();
      const response = captain.waitForResponse(r => new URL(r.url()).pathname === '/captain/parcels/' + parcel.id + '/exception');
      await panel.getByRole('button', { name: 'تسجيل تعذّر التسليم', exact: true }).click();
      const r = await response;
      assert.equal(r.status(), 200);
      parcel = await r.json();
    };
    await report('طرد تالف');
    await panel.getByText(/الإرجاع غير متاح لهذا السبب/).waitFor();
    await accessibility(captain, '[data-testid="captain-parcel-' + parcel.id + '"]');
    await screenshot(captain, 'captain-parcel-policy');
    assert.equal(await panel.getByRole('button', { name: 'تم الإرجاع للمرسل', exact: true }).count(), 0);
    await coverage.checkpoint(op);await op.reload();
    await openOperatorSection(op, 'الطرود واللوجستيات');
    const row = op.getByRole('row').filter({ hasText: '#' + parcel.id });
    await row.getByRole('button', { name: 'إغلاق التعذّر', exact: true }).click();
    const dialog = op.getByRole('dialog');
    await dialog.getByText('سياسة الطرد لا تسمح بالإرجاع لهذا السبب.', { exact: true }).waitFor();
    await accessibility(op, '[role="dialog"]');
    await dialog.getByRole('combobox').click();
    assert.equal(await op.getByRole('option', { name: 'تم الإرجاع للمرسل', exact: true }).count(), 0);
    await dialog.getByRole('button', { name: 'إلغاء', exact: true }).click();
    let response = captain.waitForResponse(r => new URL(r.url()).pathname === '/captain/parcels/' + parcel.id + '/transition');
    await panel.getByRole('button', { name: 'إعادة المحاولة', exact: true }).click();
    let r = await response;
    assert.equal(r.status(), 200);
    parcel = await r.json();
    await report('رفض الاستلام');
    response = captain.waitForResponse(r => new URL(r.url()).pathname === '/captain/parcels/' + parcel.id + '/transition');
    await panel.getByRole('button', { name: 'تم الإرجاع للمرسل', exact: true }).click();
    r = await response;
    assert.equal(r.status(), 200);
    parcel = await r.json();
    assert.equal(parcel.status, 'returned');
    assert.equal(parcel.parcelPolicyVersion, published.version);
    console.log('PASS Customer, Captain and Operator enforce the committed parcel policy after a newer publication');
  } finally {
    try{await coverage.finishAll();}finally{await browser.close();};
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
