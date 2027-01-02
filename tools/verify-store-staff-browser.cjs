const { screenshotPath } = require('./browser-artifacts.cjs');
// Run against the synthetic --staff-policy-demo profile. Publishes and restores
// policy values, accepts and revokes a test invitation, and restores the estimate.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { randomUUID } = require('node:crypto');
const { spawnSync } = require('node:child_process');
const net = require('node:net');
const { chromium } = require(process.env.BTHWANI_PLAYWRIGHT_MODULE ||
  path.join(process.cwd(), '.git/bthwani-browser-tools/node_modules/playwright-core'));
let invitationSecret = '';
const state = process.env.BTHWANI_SYNTHETIC_STATE;
const axe = process.env.BTHWANI_AXE_PATH;
const port = process.env.BTHWANI_PORT || '60279';
if (!state || !axe || !/^\d+$/.test(port)) throw Error('Provide synthetic state, axe path and local port');

async function login(browser, credentials, host = credentials) {
  const context = await browser.newContext({ locale: 'ar', viewport: { width: 1440, height: 1000 } });
  const origin = 'http://' + host + '.localhost:' + port;
  const [identifier, password] = fs.readFileSync(path.join(state, credentials + '.txt'), 'utf8').trim().split('\n');
  const flow = await (await context.request.get(origin + '/self-service/login/browser', { headers: { Accept: 'application/json' } })).json();
  const csrf_token = flow.ui.nodes.find(n => n.attributes.name === 'csrf_token').attributes.value;
  const response = await context.request.post(origin + '/self-service/login?flow=' + encodeURIComponent(flow.id), {
    headers: { Accept: 'application/json', Origin: origin, Referer: origin + '/' },
    data: { method: 'password', identifier, password, csrf_token }, maxRedirects: 0,
  });
  assert.ok(response.ok() || response.status() === 303, 'Login failed: ' + credentials);
  const me = await context.request.get(origin + '/me');
  assert.equal(me.status(), 200);
  const scope = me.headers()['x-merchant-context'];
  assert.match(scope || '', /^[a-f0-9]{64}$/);
  const headers = { Origin: origin, Referer: origin + '/', 'X-Merchant-Context': scope };
  return { context, origin, headers, profile: await me.json(), scope };
}
async function registerRecipient(browser) {
  const context = await browser.newContext({ locale: 'ar', viewport: { width: 1440, height: 1000 } });
  const origin = 'http://merchant.localhost:' + port;
  const identifier = randomUUID() + '@example.invalid';
  const password = randomUUID() + 'aA1!';
  const flow = await (await context.request.get(origin + '/self-service/registration/browser',
    { headers: { Accept: 'application/json' } })).json();
  const csrf_token = flow.ui.nodes.find(n => n.attributes.name === 'csrf_token').attributes.value;
  const response = await context.request.post(origin + '/self-service/registration?flow=' + encodeURIComponent(flow.id), {
    headers: { Accept: 'application/json', Origin: origin, Referer: origin + '/' },
    data: { method: 'password', password, traits: { email: identifier }, csrf_token }, maxRedirects: 0,
  });
  assert.ok(response.ok() || response.status() === 303, 'Synthetic registration failed');
  const me = await context.request.get(origin + '/me');
  assert.equal(me.status(), 404, 'New provider identity should not have a product account yet');
  const scope = me.headers()['x-merchant-context'];
  assert.match(scope || '', /^[a-f0-9]{64}$/);
  return { context, origin, credentials: [identifier, password],
    headers: { Origin: origin, Referer: origin + '/', 'X-Merchant-Context': scope }, scope };
}
async function json(response, status = 200) {
  assert.equal(response.status(), status, response.url());
  return response.json();
}
async function accessibility(page, selector, operator = false) {
  await page.locator(selector).first().waitFor({ state: 'visible' });
  await page.evaluate(async () => {
    const animations = document.getAnimations().filter(animation =>
      animation.effect?.getComputedTiming().iterations !== Infinity);
    await Promise.race([
      Promise.allSettled(animations.map(animation => animation.finished)),
      new Promise(resolve => setTimeout(resolve, 2000)),
    ]);
  });
  if (operator) {
    assert.equal(await page.locator('.ant-config-provider, .ant-layout, .ant-card').first().evaluate(el =>
      !!el.closest('[dir="rtl"]') || getComputedStyle(el).direction === 'rtl'), true);
  } else assert.equal(await page.locator('html').getAttribute('dir'), 'rtl');
  await page.addScriptTag({ path: axe });
  const violations = await page.evaluate(async selector =>
    (await window.axe.run(document.querySelector(selector), {
      runOnly: { type: 'tag', values: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'] },
    })).violations.map(v => ({ id: v.id, targets: v.nodes.map(n => n.target) })), selector);
  assert.deepEqual(violations, []);
}
async function effortMeter(context) {
  const counts = { clicks: 0, entries: 0, navigations: 0 };
  await context.exposeBinding('recordEffort', (_, kind) => {
    if (kind === 'clicks' || kind === 'entries') counts[kind]++;
  });
  await context.addInitScript(() => {
    document.addEventListener('click', () => void window.recordEffort('clicks'), true);
    document.addEventListener('input', () => void window.recordEffort('entries'), true);
  });
  context.on('page', page => page.on('framenavigated', frame => {
    if (frame === page.mainFrame()) counts.navigations++;
  }));
  return () => ({ ...counts });
}
function effortDifference(before, after) {
  return Object.fromEntries(Object.keys(before).map(key => [key, after[key] - before[key]]));
}
async function staffPerformance(storeId, credentials) {
  if (process.env.BTHWANI_VERIFY_STAFF_K6 !== '1') return;
  const apiPort = Number(process.env.BTHWANI_STAFF_API_PORT || 60282);
  await new Promise((resolve, reject) => {
    const socket = net.connect(apiPort, '127.0.0.1');
    socket.setTimeout(3000);
    socket.once('connect', () => { socket.end(); resolve(); });
    socket.once('timeout', () => { socket.destroy(); reject(Error('Local API port timed out')); });
    socket.once('error', reject);
  });
  const [identifier, password] = credentials ||
    fs.readFileSync(path.join(state, 'customer.txt'), 'utf8').trim().split('\n');
  const result = spawnSync(process.env.BTHWANI_K6_PATH ||
    path.join(process.env.HOME, '.local/share/bthwani/toolchain/k6-2.4.0/k6'),
    ['run', '--no-usage-report', 'infra/performance/synthetic-store-staff.js'], {
      encoding: 'utf8',
      env: { ...process.env, BTHWANI_API_URL: 'http://127.0.0.1:' + apiPort,
        BTHWANI_IDENTITY_URL: 'http://127.0.0.1:60281', BTHWANI_STORE_ID: String(storeId),
        BTHWANI_LOGIN_IDENTIFIER: identifier, BTHWANI_LOGIN_PASSWORD: password },
    });
  if (result.error) throw result.error;
  console.log(result.stdout);
  assert.equal(result.status, 0, 'Staff k6 thresholds failed: ' + result.stderr);
}
(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  let cleanup;
  try {
    const operator = await login(browser, 'operator');
    const owner = await login(browser, 'merchant');
    let recipient;
    const get = (who, url) => who.context.request.get(who.origin + url, { headers: who.headers });
    const post = (who, url, data) => who.context.request.post(who.origin + url, { headers: who.headers, data });
    const put = (who, url, data) => who.context.request.put(who.origin + url, { headers: who.headers, data });
    const policyUrl = '/operator/store-staff-policy';
    const originalPolicy = await json(await get(operator, policyUrl));
    assert.ok(originalPolicy.version > 0 && originalPolicy.roles.includes('manager'), 'Seed a manager policy first');
    const workspaces = await json(await get(owner, '/me/store-workspaces'));
    const store = workspaces.find(s => s.name === 'مخبز التجربة' && s.access === 'owner');
    assert.ok(store, 'Synthetic bakery owner workspace missing');
    const base = '/stores/' + store.storeId;
    const invitationsUrl = base + '/staff-invitations';
    const priorInvitations = new Set((await json(await get(owner, invitationsUrl))).map(i => i.id));
    const originalEstimate = await json(await get(owner, base + '/preparation-estimate'));
    let publishedPolicy, changedEstimate, issuedId;
    // Restore only changes made by this run. Never overwrite an unrelated newer revision.
    cleanup = async () => {
      const errors = [];
      try {
        const rows = await json(await get(owner, invitationsUrl));
        for (const row of rows.filter(i => !priorInvitations.has(i.id) &&
          i.id === issuedId && ['pending', 'accepted'].includes(i.status))) {
          await json(await post(owner, invitationsUrl + '/' + row.id + '/revoke',
            { requestId: randomUUID(), expectedRevision: row.revision }));
        }
      } catch (e) { errors.push(e); }
      if (changedEstimate) {
        try {
          const current = await json(await get(owner, base + '/preparation-estimate'));
          if (current.minutes === changedEstimate.minutes && current.revision === changedEstimate.revision)
            await json(await put(owner, base + '/preparation-estimate',
              { requestId: randomUUID(), revision: current.revision, minutes: originalEstimate.minutes }));
          else if (current.revision !== originalEstimate.revision) throw Error('Estimate changed concurrently');
        } catch (e) { errors.push(e); }
      }
      if (publishedPolicy) {
        try {
          const current = await json(await get(operator, policyUrl));
          if (current.version === publishedPolicy.version &&
            current.maximumInvitationSeconds === publishedPolicy.maximumInvitationSeconds)
            await json(await put(operator, policyUrl, { requestId: randomUUID(), expectedVersion: current.version,
              roles: originalPolicy.roles, maximumInvitationSeconds: originalPolicy.maximumInvitationSeconds,
              maximumAccessSeconds: originalPolicy.maximumAccessSeconds }));
          else if (current.version !== originalPolicy.version) throw Error('Policy changed concurrently');
        } catch (e) { errors.push(e); }
      }
      if (errors.length) throw new AggregateError(errors, 'Synthetic cleanup failed: ' + errors.map(e => e.message).join('; '));
    };
    const op = await operator.context.newPage();
    await op.goto(operator.origin);
    await op.getByRole('button', { name: 'إدارة المتاجر', exact: false }).click({ timeout: 60000 });
    await op.getByRole('button', { name: 'اعتماد المتاجر', exact: false }).click();
    await op.getByRole('button', { name: 'سياسة دعوات الموظفين', exact: true }).click({ timeout: 30000 });
    await op.getByRole('button', { name: 'إنشاء إصدار سياسة' }).click({ timeout: 60000 });
    await accessibility(op, '.ant-form', true);
    await op.screenshot({ path: screenshotPath('bthwani-staff-operator.png'), fullPage: true });
    const invitationInput = op.getByLabel(/أقصى مدة للدعوة بالثواني/);
    const nextSeconds = originalPolicy.maximumInvitationSeconds < 2592000
      ? originalPolicy.maximumInvitationSeconds + 60 : originalPolicy.maximumInvitationSeconds - 60;
    await invitationInput.fill(String(nextSeconds));
    await op.getByRole('button', { name: 'مراجعة الاعتماد' }).click();
    await accessibility(op, '.ant-modal', true);
    publishedPolicy = { version: originalPolicy.version + 1, maximumInvitationSeconds: nextSeconds };
    await op.getByRole('button', { name: 'تأكيد الاعتماد' }).click();
    await op.getByText(/اعتُمد إصدار السياسة/).waitFor({ timeout: 30000 });
    publishedPolicy = await json(await get(operator, policyUrl));
    assert.equal(publishedPolicy.maximumInvitationSeconds, nextSeconds);
    const ownerEffort = await effortMeter(owner.context);
    const mp = await owner.context.newPage();
    await mp.goto(owner.origin);
    await mp.getByRole('button', { name: 'تغيير المتجر' }).click({ timeout: 60000 });
    await mp.getByRole('button', { name: store.name, exact: true }).click();
    await mp.getByRole('button', { name: 'الموظفون', exact: true }).click({ timeout: 60000 });
    const panel = mp.locator('[data-testid="merchant-staff-panel"]');
    const ownerBefore = ownerEffort();
    await accessibility(mp, '[data-testid="merchant-staff-panel"]');
    await mp.screenshot({ path: screenshotPath('bthwani-staff-owner-invite.png'), fullPage: true });
    const issuedResponse = mp.waitForResponse(r => r.request().method() === 'POST' &&
      new URL(r.url()).pathname === invitationsUrl, { timeout: 30000 });
    await panel.getByRole('button', { name: 'إنشاء رمز الدعوة', exact: true }).click();
    const issued = await json(await issuedResponse);
    issuedId = issued.invitation.id;
    invitationSecret = issued.token;
    assert.ok(typeof invitationSecret === 'string' && /^[A-Za-z0-9_-]{43}$/.test(invitationSecret), 'Missing invitation token');
    await panel.getByText('تم تأكيد العملية وتحديث البيانات.').waitFor({ timeout: 30000 });
    await owner.context.grantPermissions(['clipboard-read', 'clipboard-write'], { origin: owner.origin });
    await panel.getByRole('button', { name: 'نسخ الرمز', exact: true }).click();
    assert.ok(await mp.evaluate(async () => navigator.clipboard.readText()) === invitationSecret, 'Invitation copy failed');
    // The opt-in path creates a synthetic provider identity after issuance.
    recipient = process.env.BTHWANI_VERIFY_FRESH_STAFF === '1'
      ? await registerRecipient(browser) : await login(browser, 'customer', 'merchant');
    const recipientEffort = await effortMeter(recipient.context);
    const rp = await recipient.context.newPage();
    await rp.goto(recipient.origin);
    if (recipient.credentials) {
      await rp.getByRole('button', { name: 'إكمال إنشاء الحساب', exact: true }).click({ timeout: 60000 });
    }
    await rp.getByRole('button', { name: 'دعوات المتاجر', exact: true }).click({ timeout: 60000 });
    const recipientBefore = recipientEffort();
    const invitation = (await json(await get(owner, invitationsUrl))).find(i =>
      i.id === issuedId && !priorInvitations.has(i.id) && i.personId === null && i.status === 'pending');
    assert.ok(invitation, 'Pending first-login invitation missing');
    const ownerRow = panel.getByTestId('staff-invitation-' + invitation.id);
    await ownerRow.getByText('دعوة لم تُربط بحساب بعد', { exact: true }).waitFor();
    const inbox = rp.locator('[data-testid="merchant-invitation-inbox"]');
    await inbox.getByLabel('رمز الدعوة').fill(invitationSecret);
    await inbox.getByRole('button', { name: 'مراجعة الدعوة', exact: true }).click();
    await inbox.getByText(store.name, { exact: true }).waitFor({ timeout: 30000 });
    await accessibility(rp, '[data-testid="merchant-invitation-inbox"]');
    await inbox.getByRole('button', { name: 'قبول الدعوة', exact: true }).click();
    const workspace = rp.locator('[data-testid="merchant-staff-workspace"]');
    await workspace.waitFor({ timeout: 30000 });
    console.log('Invitation interaction counts', JSON.stringify({
      owner: effortDifference(ownerBefore, ownerEffort()),
      recipient: effortDifference(recipientBefore, recipientEffort()),
    }));
    await staffPerformance(store.storeId, recipient.credentials);
    await accessibility(rp, '[data-testid="merchant-staff-workspace"]');
    const estimate = rp.locator('[data-testid="store-preparation-estimate"]');
    await estimate.getByLabel('وقت التجهيز بالدقائق').waitFor();
    await rp.screenshot({ path: screenshotPath('bthwani-staff-merchant.png'), fullPage: true });
    const nextMinutes = originalEstimate.minutes === null ? 15 : originalEstimate.minutes + 1;
    await estimate.getByLabel('وقت التجهيز بالدقائق').fill(String(nextMinutes));
    await estimate.getByRole('button', { name: 'مراجعة تقدير التجهيز' }).click();
    changedEstimate = { minutes: nextMinutes, revision: String(BigInt(originalEstimate.revision) + 1n) };
    await estimate.getByRole('button', { name: 'تأكيد حفظ التقدير' }).click();
    await estimate.getByText(/تم تأكيد حفظ تقدير التجهيز/).waitFor({ timeout: 30000 });
    changedEstimate = await json(await get(owner, base + '/preparation-estimate'));
    assert.equal(changedEstimate.minutes, nextMinutes);
    await workspace.getByRole('button', { name: 'المنتجات', exact: true }).click();
    await rp.locator('[data-testid="staff-catalog-workspace"]').getByText('عروض المتجر', { exact: true }).waitFor();
    await rp.locator('[data-testid="staff-catalog-workspace"]').getByRole('button', { name: 'تعديل السعر والتوفر' }).first().waitFor({ timeout: 30000 });
    await accessibility(rp, '[data-testid="staff-catalog-workspace"]');
    await workspace.getByRole('button', { name: 'الطلبات', exact: true }).click();
    await rp.locator('[data-testid="staff-orders-workspace"]').getByText('طلبات المتجر', { exact: true }).waitFor();
    await accessibility(rp, '[data-testid="staff-orders-workspace"]');
    const active = (await json(await get(owner, invitationsUrl))).find(i => i.id === invitation.id);
    assert.equal(active.status, 'accepted');
    const staleRow = panel.getByTestId('staff-invitation-' + invitation.id).filter({ hasText: 'بانتظار أول دخول وقبول الدعوة' });
    if (await staleRow.count() === 1) {
      await staleRow.getByRole('button', { name: 'سحب الدعوة والصلاحية' }).click();
      const conflict = mp.waitForResponse(r => r.request().method() === 'POST' &&
        new URL(r.url()).pathname === invitationsUrl + '/' + invitation.id + '/revoke');
      await staleRow.getByRole('button', { name: 'تأكيد السحب' }).click();
      assert.equal((await conflict).status(), 409);
      await panel.getByText(/تغيّر إصدار الدعوة/).waitFor({ timeout: 30000 });
    }
    await panel.getByRole('button', { name: 'تحديث الدعوات' }).click();
    const row = panel.getByTestId('staff-invitation-' + invitation.id).filter({ hasText: 'مقبولة' });
    await row.getByRole('button', { name: 'سحب الدعوة والصلاحية' }).click();
    const revokedResponse = mp.waitForResponse(r => r.request().method() === 'POST' &&
      new URL(r.url()).pathname === invitationsUrl + '/' + invitation.id + '/revoke', { timeout: 30000 });
    await row.getByRole('button', { name: 'تأكيد السحب' }).click();
    const revoked = await revokedResponse;
    assert.ok(revoked.ok(), 'Revoke failed: ' + revoked.status());
    await panel.getByText('مسحوبة', { exact: true }).first().waitFor({ timeout: 30000 });
    assert.equal((await json(await get(owner, invitationsUrl))).find(i => i.id === invitation.id).status, 'revoked');
    const denied = await get(recipient, base + '/preparation-estimate');
    assert.ok([401, 403, 404].includes(denied.status()), 'Revoked manager must be denied');
    assert.ok(!(await json(await get(recipient, '/me/store-workspaces'))).some(s => s.storeId === store.storeId));
    await workspace.getByRole('button', { name: 'تحديث صلاحيات المتاجر' }).first().click();
    await workspace.waitFor({ state: 'hidden', timeout: 30000 });
    console.log('PASS staff policy, invitation, manager estimate/catalog/orders, revocation, denial, RTL and axe');
  } finally {
    try { if (cleanup) await cleanup(); } finally { await browser.close(); }
  }
})().catch(e => { const message = String(e.stack || e.message); console.error(invitationSecret ? message.replaceAll(invitationSecret, '[redacted]') : message); process.exitCode = 1; });
