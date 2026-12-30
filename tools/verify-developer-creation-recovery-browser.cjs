// Run against the synthetic developer profile. Created resources are revoked.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { chromium } = require(process.env.BTHWANI_PLAYWRIGHT_MODULE || path.join(process.cwd(), '.git/bthwani-browser-tools/node_modules/playwright-core'));
const state = process.env.BTHWANI_SYNTHETIC_STATE;
const store = Number(process.env.STORE_ID);
const port = process.env.BTHWANI_PORT || '60279';
if (!state || !Number.isSafeInteger(store) || store < 1 || !/^\d+$/.test(port)) throw Error('Provide synthetic state and store');

(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  const context = await browser.newContext({ locale: 'ar', viewport: { width: 1440, height: 1000 } });
  const origin = 'http://operator.localhost:' + port;
  const headers = { Origin: origin, Referer: origin + '/' };
  const post = (url, data) => context.request.post(origin + url, { headers, data });
  const created = [];
  try {
    const [identifier, password] = fs.readFileSync(path.join(state, 'operator.txt'), 'utf8').trim().split('\n');
    const flow = await (await context.request.get(origin + '/self-service/login/browser', { headers: { Accept: 'application/json' } })).json();
    const csrf_token = flow.ui.nodes.find(n => n.attributes.name === 'csrf_token').attributes.value;
    const login = await context.request.post(origin + '/self-service/login?flow=' + encodeURIComponent(flow.id), {
      headers: { ...headers, Accept: 'application/json' }, data: { method: 'password', identifier, password, csrf_token }, maxRedirects: 0
    });
    assert.ok(login.ok() || login.status() === 303);
    const page = await context.newPage();
    await page.goto(origin);
    await page.getByRole('button', { name: 'إدارة المنصة', exact: true }).click();
    await page.getByRole('button', { name: 'إدارة المطورين', exact: true }).click();
    const credentialPath = '/operator/developer/credentials';
    const webhookPath = '/operator/developer/webhooks';
    let lost, lostPrefix;
    let releaseRead, markHeld, markReleased;
    const gate = new Promise(resolve => { releaseRead = resolve; });
    const held = new Promise(resolve => { markHeld = resolve; });
    const released = new Promise(resolve => { markReleased = resolve; });
    let delayFirstRead = true;
    await page.route('**/operator/developer/management-requests/*/resolve', async route => {
      if (!delayFirstRead) return route.continue();
      delayFirstRead = false;
      const response = await route.fetch();
      markHeld();
      await gate;
      await route.fulfill({ response });
      markReleased();
    });
    const intercept = async route => {
      if (route.request().method() !== 'POST') return route.continue();
      const response = await route.fetch();
      assert.equal(response.status(), 201);
      const item = await response.json();
      lost = item.id;
      lostPrefix = item.keyPrefix;
      created.push({ path: new URL(route.request().url()).pathname, id: item.id });
      await route.abort('failed');
    };
    await page.route('**/operator/developer/credentials', intercept);
    await page.getByPlaceholder('نطاق المتجر (مثال: store:123)').first().fill('store:' + store);
    await page.getByPlaceholder('orders:read, webhooks:manage').fill('orders:read');
    await page.getByRole('button', { name: 'إنشاء مفتاح', exact: true }).click();
    await page.getByText('تعذر تأكيد نتيجة الإجراء').waitFor();
    await held;
    await page.getByRole('button', { name: 'تحديث بيانات المطورين' }).click();
    await page.getByText(new RegExp('العنصر #' + lost)).waitFor();
    const oldPrefix = lostPrefix;
    const unrelated = await post(credentialPath, { requestId: crypto.randomUUID(), ownerScope: 'store:' + store, scopes: ['orders:read'] });
    assert.equal(unrelated.status(), 201);
    created.push({ path: credentialPath, id: (await unrelated.json()).id });
    await page.getByRole('button', { name: 'إلغاء العنصر المحدد' }).click();
    await page.locator('.ant-popconfirm .ant-btn-primary').click();
    await page.getByText('تعذر تأكيد نتيجة الإجراء').waitFor({ state: 'hidden' });
    await page.unroute('**/operator/developer/credentials', intercept);
    await page.getByText('نقاط Webhook', { exact: true }).click();
    await page.route('**/operator/developer/webhooks', intercept);
    await page.getByPlaceholder('نطاق المتجر (مثال: store:123)').last().fill('store:' + store);
    await page.getByPlaceholder('https://hooks.example.com/events').fill('https://example.com/synthetic-hook');
    await page.getByPlaceholder('order.created, order.status_changed').fill('order.created');
    await page.getByRole('button', { name: 'تسجيل نقطة', exact: true }).click();
    await page.getByText('تعذر تأكيد نتيجة الإجراء').waitFor();
    await page.getByText(new RegExp('العنصر #' + lost)).waitFor();
    const webhookId = lost;
    releaseRead();
    await released;
    await page.waitForTimeout(250);
    const currentRecovery = page.getByText(new RegExp('العنصر #' + webhookId));
    await currentRecovery.waitFor();
    assert.ok(!(await currentRecovery.innerText()).includes(oldPrefix));
    await page.getByRole('button', { name: 'إلغاء العنصر المحدد' }).click();
    await page.locator('.ant-popconfirm .ant-btn-primary').click();
    await page.getByText('تعذر تأكيد نتيجة الإجراء').waitFor({ state: 'hidden' });
    await page.unroute('**/operator/developer/webhooks', intercept);
    let abandoned;
    await page.route('**/operator/developer/webhooks', async route => {
      if (route.request().method() !== 'POST') return route.continue();
      abandoned = route.request().postDataJSON();
      await route.abort('failed');
    });
    await page.getByPlaceholder('نطاق المتجر (مثال: store:123)').last().fill('store:' + store);
    await page.getByPlaceholder('https://hooks.example.com/events').fill('https://example.com/synthetic-hook');
    await page.getByPlaceholder('order.created, order.status_changed').fill('order.created');
    await page.getByRole('button', { name: 'تسجيل نقطة', exact: true }).click();
    await page.getByRole('button', { name: 'إغلاق المحاولة المعلقة' }).click();
    await page.getByText('أُغلقت محاولة الإنشاء ولم تنشئ عنصرًا.').waitFor();
    const late = await post(webhookPath, abandoned);
    assert.equal(late.status(), 409);
    await page.getByRole('button', { name: 'راجعت القائمة' }).click();
    console.log('PASS lost credential/webhook creation, targeted revocation and abandoned-request fencing');
  } finally {
    for (const item of created) {
      const response = await context.request.get(origin + item.path + (item.path.endsWith('credentials') ? '?id=' + item.id : ''));
      const row = (await response.json()).items.find(r => r.id === item.id);
      if (row?.state === 'active') await post(item.path + '/' + item.id + '/revoke', { revision: row.revision });
    }
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
