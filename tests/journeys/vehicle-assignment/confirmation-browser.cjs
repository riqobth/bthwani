const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { default: AxeBuilder } = require('@axe-core/playwright');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openMerchantSection } = require('../_shared/merchant-navigation.cjs');
let stage = 'login';

async function accessibility(page, region) {
  await region.evaluate(element => element.setAttribute('data-vehicle-a11y', ''));
  const result = await new AxeBuilder({ page }).include('[data-vehicle-a11y]')
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
  assert.deepEqual(result.violations.map(v => ({ id: v.id, targets: v.nodes.map(n => n.target) })), []);
}

async function vehicleAccessibility(page, label) {
  const region = page.getByText(label, { exact: true });
  await region.evaluate(element => element.parentElement.setAttribute('data-vehicle-a11y', ''));
  const result = await new AxeBuilder({ page }).include('[data-vehicle-a11y]')
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
  assert.deepEqual(result.violations.map(v => ({ id: v.id, targets: v.nodes.map(n => n.target) })), []);
}

(async () => {
  const [origin, [merchant, captain, customer], , orderId] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  const button = (page, name) => page.getByRole('button', { name, exact: true });
  async function login(role, credentials, width) {
    const context = await browser.newContext({ viewport: { width, height: 850 } });
    const page = await context.newPage();
    await serveFixtureRole(page, origin, role);
    await page.goto(origin + (role === 'customer' ? '/?account=1' : ''));
    await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(credentials[0]);
    await page.getByLabel('كلمة المرور', { exact: true }).fill(credentials[1]);
    await button(page, 'دخول').click();
    return page;
  }
  async function sendOffer(page, picker) {
    await picker.getByRole('button', { name: 'اختيار كابتن بثواني محدد' }).click();
    await picker.getByRole('button', { name: /كابتن #3/ }).click();
    const sent = page.waitForResponse(r => new URL(r.url()).pathname.endsWith('/offer-captain') && r.request().method() === 'POST');
    await picker.getByRole('button', { name: 'تأكيد إرسال العرض' }).click();
    assert.equal((await sent).status(), 200);
  }
  try {
    const m = await login('merchant', merchant, 1280);
    await openMerchantSection(m, 'الطلبات', 'Confirmation Store');
    const picker = m.getByTestId('merchant-captain-picker-' + orderId);
    await accessibility(m, picker);
    await sendOffer(m, picker);

    const c = await login('captain', captain, 390);
    await c.getByText(/Sedan.*white.*CONF-101/).waitFor();
    await c.getByText('راجع منطقة التوصيل والمركبة قبل قبول العرض.', { exact: true }).waitFor();
    await vehicleAccessibility(c, 'المركبة المختارة للقبول');
    assert.equal(await button(c, 'قبول المهمة').isEnabled(), true);
    await button(c, 'المزيد').click();
    await button(c, 'المركبة').click();
    await c.getByText('CONF-202', { exact: false }).waitFor();
    const cards = c.getByRole('button', { name: 'اختيار كمفضلة', exact: true });
    const selected = c.waitForResponse(r => new URL(r.url()).pathname === '/captain/vehicle-registry/selection' && r.request().method() === 'PUT');
    await cards.first().click();
    assert.equal((await selected).status(), 200);
    await button(c, 'العودة إلى المهمة').click();
    await c.getByText(/Bike.*black.*CONF-202/).waitFor();
    await c.getByText('العرض مرتبط بمركبة سابقة. اطلب من المتجر إصدار عرض جديد.', { exact: true }).waitFor();
    assert.equal(await button(c, 'قبول المهمة').isDisabled(), true);
    await vehicleAccessibility(c, 'العرض مرتبط بمركبة سابقة. اطلب من المتجر إصدار عرض جديد.');

    stage = 'merchant reoffer';
    await button(m, 'تحديث الطلبات والتوصيل').click();
    await picker.getByRole('button', { name: 'اختيار كابتن بثواني محدد' }).waitFor();
    await sendOffer(m, picker);
    stage = 'captain acceptance';
    await button(c, 'تحديث الآن').click();
    await c.getByText(/Bike.*black.*CONF-202/).waitFor();
    const accepted = c.waitForResponse(r => new URL(r.url()).pathname.endsWith('/delivery') && r.request().method() === 'POST');
    await button(c, 'قبول المهمة').click();
    const response = await accepted;
    assert.equal(response.status(), 200);
    const body = response.request().postDataJSON();
    assert.ok(body.vehicleId > 0 && body.selectionRevision > 1 && body.identityRevision > 0);
    await c.getByText('المركبة المعتمدة للمهمة', { exact: true }).waitFor();
    await c.getByText('انتظر إذن المتجر قبل استلام الطلب.', { exact: true }).filter({visible:true}).first().waitFor();

    stage = 'customer readback';
    const u = await login('customer', customer, 430);
    const reads = [];
    u.on('response', response => {
      if (new URL(response.url()).pathname === '/orders/page') reads.push(response);
    });
    await button(u, 'طلباتي').click();
    const order = u.getByTestId('customer-history-order-' + orderId);
    try {
      await order.waitFor({ timeout: 12000 });
    } catch (error) {
      console.error('Customer order page responses', JSON.stringify(reads.map(response => response.status())));
      throw error;
    }
    await order.getByText('المركبة المعتمدة للمهمة', { exact: true }).waitFor();
    await order.getByText(/Bike.*black.*CONF-202/).waitFor();
    await vehicleAccessibility(u, 'المركبة المعتمدة للمهمة');
    await button(m, 'تحديث الطلبات والتوصيل').click();
    await m.getByText('المركبة المعتمدة للمهمة', { exact: true }).waitFor();
    console.log('PASS targeted offer, stale selection, reoffer, confirmation and participant readback');
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(stage, error.message); process.exitCode = 1; });
