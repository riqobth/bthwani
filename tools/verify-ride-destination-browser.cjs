// Verify the local synthetic passenger destination change journey in three applications.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { randomUUID } = require('node:crypto');
const { execFileSync } = require('node:child_process');
const { chromium } = require(process.env.BTHWANI_PLAYWRIGHT_MODULE ||
  path.join(process.cwd(), '.git/bthwani-browser-tools/node_modules/playwright-core'));
const state = process.env.BTHWANI_SYNTHETIC_STATE;
const container = process.env.BTHWANI_DEV_DB_CONTAINER;
const axePath = process.env.BTHWANI_AXE_PATH;
const port = process.env.BTHWANI_PORT || '60279';
if (!state || !axePath || !/^\d+$/.test(port) || !/^bthwani-live-[a-f0-9]+-development-db-1$/.test(container || '')) {
  throw Error('Provide the local synthetic state, development database container and axe path');
}
function sql(statement) {
  return execFileSync('docker', ['exec', '-i', container, 'psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', 'stores'],
    { input: statement, encoding: 'utf8', maxBuffer: 1024 * 1024 }).trim();
}
async function login(browser, role) {
  const context = await browser.newContext({ locale: 'ar', viewport: { width: 1440, height: 1000 } });
  const origin = `http://${role}.localhost:${port}`;
  const [identifier, password] = fs.readFileSync(`${state}/${role}.txt`, 'utf8').trim().split('\n');
  const flow = await (await context.request.get(`${origin}/self-service/login/browser`, { headers: { Accept: 'application/json' } })).json();
  const csrf_token = flow.ui.nodes.find(n => n.attributes.name === 'csrf_token').attributes.value;
  const response = await context.request.post(`${origin}/self-service/login?flow=${flow.id}`, {
    headers: { Accept: 'application/json', Origin: origin, Referer: origin + '/' },
    data: { method: 'password', identifier, password, csrf_token }, maxRedirects: 0,
  });
  assert.ok(response.ok() || response.status() === 303, role + ' login');
  const identity = await (await context.request.get(origin + '/sessions/whoami')).json();
  assert.match(identity.identity.id, /^[0-9a-f-]{36}$/i);
  return { context, origin, subject: identity.identity.id, page: await context.newPage() };
}
async function audit(page, role) {
  assert.equal(await page.locator('html').getAttribute('dir'), 'rtl', role + ' RTL');
  await page.addScriptTag({ path: axePath });
  const violations = await page.evaluate(async () => (await window.axe.run(document, {
    runOnly: { type: 'tag', values: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'] },
  })).violations.map(v => v.id));
  assert.deepEqual(violations, [], role + ' accessibility');
}
(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  const sessions = [];
  let ride;
  try {
    const customer = await login(browser, 'customer'); sessions.push(customer);
    const captain = await login(browser, 'captain'); sessions.push(captain);
    const operator = await login(browser, 'operator'); sessions.push(operator);
    const area = Number(sql('SELECT id FROM geography.service_areas WHERE active ORDER BY id LIMIT 1;'));
    assert.ok(Number.isSafeInteger(area) && area > 0, 'active synthetic area');
    const create = await customer.context.request.post(customer.origin + '/mobility/rides', {
      headers: { Origin: customer.origin }, data: {
        requestId: randomUUID(), pickupAreaId: area, pickupAddress: 'Browser pickup',
        pickupLatitude: 15, pickupLongitude: 44, dropoffAreaId: area, dropoffAddress: 'Browser original',
        dropoffLatitude: 15.01, dropoffLongitude: 44.01, vehicleClass: 'economy',
      },
    });
    assert.equal(create.status(), 201, 'create synthetic ride');
    ride = (await create.json()).id;
    assert.ok(Number.isSafeInteger(ride) && ride > 0);
    // Seed an assigned, in-progress synthetic ride without requiring a real vehicle or trip.
    const captainId = Number(sql(`SELECT person_id FROM identity.identity_links WHERE provider_subject='${captain.subject}';`));
    assert.ok(Number.isSafeInteger(captainId) && captainId > 0);
    sql(`SET session_replication_role=replica;
      UPDATE mobility.rides SET status='in_progress',captain_person_id=${captainId},fare_minor=90000,
       fare_currency='YER',fare_approved_revision=revision WHERE id=${ride};
      SET session_replication_role=origin;
      INSERT INTO mobility.ride_fare_offers(ride_id,captain_id,amount_minor,ceiling_minor,currency,expires_at,selected_at)
      VALUES(${ride},${captainId},90000,100000,'YER',clock_timestamp()+interval '2 minutes',clock_timestamp());`);
    await customer.page.goto(customer.origin + '/?rides=1&from=more', { waitUntil: 'domcontentloaded' });
    const row = customer.page.getByTestId(`customer-ride-${ride}`);
    await row.getByRole('button', { name: 'طلب تغيير الوجهة' }).click({ timeout: 30000 });
    await row.getByRole('textbox', { name: 'عنوان الوجهة الجديدة' }).fill('Browser new destination');
    await row.getByRole('textbox', { name: 'خط عرض الوجهة الجديدة' }).fill('15.02');
    await row.getByRole('textbox', { name: 'خط طول الوجهة الجديدة' }).fill('44.02');
    await row.getByRole('button', { name: 'إرسال طلب تغيير الوجهة' }).click();
    await row.getByText('بانتظار عرض الكابتن').waitFor({ timeout: 15000 });
    await captain.page.goto(captain.origin + '/?page=rides', { waitUntil: 'domcontentloaded' });
    const captainRow = captain.page.getByTestId(`captain-ride-${ride}`);
    await captainRow.getByText('Browser new destination').waitFor({ timeout: 30000 });
    await captainRow.getByRole('button', { name: 'إرسال عرض الأجرة المعدلة' }).click();
    await captainRow.getByText('بانتظار موافقة الراكب').waitFor({ timeout: 15000 });
    await audit(captain.page, 'captain');
    await customer.page.reload({ waitUntil: 'domcontentloaded' });
    await row.getByRole('button', { name: 'الموافقة على الوجهة والأجرة الجديدة' }).waitFor({ timeout: 30000 });
    await audit(customer.page, 'customer');
    let dropped = false;
    await customer.page.route(`**/mobility/ride-destinations/${ride}`, async route => {
      if (route.request().method() !== 'POST') return route.continue();
      const response = await route.fetch();
      assert.equal(response.status(), 200, 'acceptance committed before response loss');
      dropped = true;
      await route.abort('failed');
    });
    await row.getByRole('button', { name: 'الموافقة على الوجهة والأجرة الجديدة' }).click();
    await row.getByText('تمت استعادة حالة الطلب.').waitFor({ timeout: 15000 });
    assert.ok(dropped, 'acceptance response was dropped');
    const result = await customer.context.request.get(`${customer.origin}/mobility/ride-destinations/${ride}`);
    const change = await result.json();
    assert.equal(change.state, 'accepted');
    assert.equal(change.destination.address, 'Browser new destination');
    assert.equal(change.appliedRevision, change.baseRevision + 1);
    await operator.page.goto(operator.origin + '/#/mobility', { waitUntil: 'domcontentloaded' });
    const operatorRow = operator.page.locator('tr').filter({ has: operator.page.getByText('#' + ride, { exact: true }) });
    await operatorRow.getByText('إلى: Browser new destination', { exact: true }).waitFor({ timeout: 30000 });
    await audit(operator.page, 'operator');
    console.log('PASS destination journey, lost-response recovery, Arabic RTL and axe for customer, captain and operator');
  } finally {
    try {
      if (ride) sql(`UPDATE mobility.rides SET status='completed',revision=revision+1 WHERE id=${ride} AND status='in_progress';`);
    } finally {
      try { await Promise.all(sessions.map(s => s.context.close())); }
      finally { await browser.close(); }
    }
  }
})().catch(error => { console.error(error.stack); process.exitCode = 1; });
