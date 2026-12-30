// Exercises synthetic Operator credential lifecycle. All created credentials
// are revoked after the check, including replacements whose responses are lost.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const crypto = require('node:crypto');
const path = require('node:path');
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
  const base = origin + '/operator/developer/credentials';
  const consumer = 'http://127.0.0.1:60282/developer/v1/orders';
  const createdIds = new Set();
  const post = (url, data) => context.request.post(url, { headers, data });
  const read = async () => {
    const res = await context.request.get(base);
    assert.equal(res.status(), 200);
    return (await res.json()).items;
  };
  const access = token => context.request.get(consumer, { headers: { Authorization: 'Bearer ' + token } });
  try {
    const [identifier, password] = fs.readFileSync(path.join(state, 'operator.txt'), 'utf8').trim().split('\n');
    const flow = await (await context.request.get(origin + '/self-service/login/browser', { headers: { Accept: 'application/json' } })).json();
    const csrf_token = flow.ui.nodes.find(n => n.attributes.name === 'csrf_token').attributes.value;
    const login = await context.request.post(origin + '/self-service/login?flow=' + encodeURIComponent(flow.id), {
      headers: { ...headers, Accept: 'application/json' }, data: { method: 'password', identifier, password, csrf_token }, maxRedirects: 0
    });
    assert.ok(login.ok() || login.status() === 303);
    const create = async expiresAt => {
      const res = await post(base, { requestId: crypto.randomUUID(), ownerScope: 'store:' + store, scopes: ['orders:read'], expiresAt });
      assert.equal(res.status(), 201);
      const item = await res.json();
      createdIds.add(item.id);
      return item;
    };
    const first = await create(new Date(Date.now() + 300000).toISOString());
    assert.equal((await access(first.token)).status(), 200);
    const rotations = await Promise.all([1, 2].map(() => post(base + '/' + first.id + '/rotate', { revision: 1 })));
    assert.deepEqual(rotations.map(r => r.status()).sort(), [200, 409]);
    const replacement = await rotations.find(r => r.status() === 200).json();
    createdIds.add(replacement.id);
    assert.equal((await access(first.token)).status(), 401);
    assert.equal((await access(replacement.token)).status(), 200);
    const expiring = await create(new Date(Date.now() + 3000).toISOString());
    await new Promise(resolve => setTimeout(resolve, 3500));
    assert.equal((await access(expiring.token)).status(), 401);
    const expiredRotation = await post(base + '/' + expiring.id + '/rotate', { revision: 1 });
    assert.equal(expiredRotation.status(), 409);
    const unrelated = await create(new Date(Date.now() + 300000).toISOString());

    const page = await context.newPage();
    await page.goto(origin);
    await page.getByRole('button', { name: 'إدارة المنصة', exact: true }).click();
    await page.getByRole('button', { name: 'إدارة المطورين', exact: true }).click();
    const row = page.getByRole('row').filter({ hasText: replacement.keyPrefix });
    await row.waitFor();
    await page.route('**/operator/developer/credentials/*/rotate', async route => {
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      createdIds.add((await response.json()).id);
      await route.abort('failed');
    });
    await row.getByRole('button', { name: 'تدوير' }).click();
    const [, otherRotation] = await Promise.all([
      page.locator('.ant-popconfirm .ant-btn-primary').click(),
      post(base + '/' + unrelated.id + '/rotate', { revision: 1 })
    ]);
    assert.equal(otherRotation.status(), 200);
    const otherReplacement = await otherRotation.json();
    createdIds.add(otherReplacement.id);
    await page.getByText('تعذر تأكيد نتيجة الإجراء').waitFor();
    const records = await read();
    const old = records.find(r => r.id === replacement.id);
    assert.equal(old.state, 'rotated');
    assert.ok(records.some(r => createdIds.has(r.id) && r.id !== first.id && r.id !== replacement.id && r.id !== expiring.id && r.state === 'active'));
    await page.getByText(new RegExp('المفتاح البديل للمفتاح #' + replacement.id + ' هو #')).waitFor();
    assert.equal((await access(replacement.token)).status(), 401);
    await page.getByRole('button', { name: 'راجعت القائمة' }).click();
    await page.getByText('تعذر تأكيد نتيجة الإجراء').waitFor({ state: 'hidden' });
    console.log('PASS concurrent rotation, expiry, old-token denial and Operator unknown-result recovery');
  } finally {
    for (const r of await read().catch(() => [])) {
      if (createdIds.has(r.id) && r.state === 'active') await post(base + '/' + r.id + '/revoke', { revision: r.revision });
    }
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
