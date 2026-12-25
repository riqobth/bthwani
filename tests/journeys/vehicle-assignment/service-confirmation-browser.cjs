const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');

let stage = 'login';
const button = (page, name) => page.getByRole('button', { name, exact: true });
(async () => {
  const [origin, [rider, courier, customer], [rideId, parcelId], [rideVehicle, parcelVehicle]] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  async function login(role, credentials, route) {
    const context = await browser.newContext({ viewport: { width: 390, height: 850 } });
    const page = await context.newPage();
    await serveFixtureRole(page, origin, role);
    await page.goto(origin + route);
    await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(credentials[0]);
    await page.getByLabel('كلمة المرور', { exact: true }).fill(credentials[1]);
    await button(page, 'دخول').click();
    return page;
  }
  try {
    for (const [kind, credentials, plate, id, vehicle, label] of [
      ['rides', rider, 'RIDE-101', rideId, rideVehicle, 'قبول الرحلة'],
      ['parcels', courier, 'PARC-101', parcelId, parcelVehicle, 'قبول الطرد'],
    ]) {
      stage = kind + ' captain confirmation';
      const driver = await login('captain', credentials, '/?page=' + kind);
      const panel = driver.getByTestId('captain-' + kind + '-panel');
      await panel.getByText('المركبة المختارة للقبول', { exact: true }).waitFor();
      await panel.getByText(new RegExp('Sedan.*white.*' + plate)).waitFor();
      const accepted = driver.waitForResponse(response =>
        new URL(response.url()).pathname === '/captain/' + kind + '/' + id + '/transition'
        && response.request().method() === 'POST');
      await button(panel, label).click();
      const response = await accepted;
      assert.equal(response.status(), 200);
      const input = response.request().postDataJSON();
      assert.equal(input.vehicleId, vehicle);
      assert.ok(input.selectionRevision > 0 && input.identityRevision > 0);
      await panel.getByText('المركبة المعتمدة للمهمة', { exact: true }).waitFor();
      await panel.getByText(new RegExp('Sedan.*white.*' + plate)).waitFor();

      stage = kind + ' customer readback';
      const buyer = await login('customer', customer, '/?account=1');
      await buyer.getByText('تسجيل الخروج', { exact: true }).waitFor();
      await button(buyer, kind === 'rides' ? 'خدمة نقل الركاب' : 'خدمة الطرود').click();
      const customerPanel = buyer.getByTestId('customer-' + kind + '-panel');
      await customerPanel.getByText('المركبة المعتمدة للمهمة', { exact: true }).waitFor();
      await customerPanel.getByText(new RegExp('Sedan.*white.*' + plate)).waitFor();
    }
    console.log('PASS Ride and Parcel vehicle confirmation and participant readback');
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(stage, error.message); process.exitCode = 1; });
