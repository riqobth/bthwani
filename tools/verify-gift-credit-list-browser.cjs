// Verify Customer wallet gift credits panel on customer.localhost.
// Verify recovery through the account list after navigation and reload.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require(
  process.env.BTHWANI_PLAYWRIGHT_MODULE ||
    path.join(process.cwd(), '.git/bthwani-browser-tools/node_modules/playwright-core'),
);

const state = process.env.BTHWANI_SYNTHETIC_STATE;
const port = process.env.BTHWANI_PORT || '60279';
const axePath = process.env.BTHWANI_AXE_PATH;

if (!state || !axePath || !/^\d+$/.test(port)) {
  throw Error('Provide BTHWANI_SYNTHETIC_STATE, BTHWANI_AXE_PATH, and local BTHWANI_PORT');
}

async function login(browser, role) {
  const context = await browser.newContext({ locale: 'ar', viewport: { width: 1440, height: 1000 } });
  const origin = `http://${role}.localhost:${port}`;
  const [identifier, password] = fs.readFileSync(`${state}/${role}.txt`, 'utf8').trim().split('\n');
  const flow = await (
    await context.request.get(`${origin}/self-service/login/browser`, {
      headers: { Accept: 'application/json' },
    })
  ).json();
  const csrf_token = flow.ui.nodes.find((n) => n.attributes.name === 'csrf_token').attributes.value;
  const res = await context.request.post(`${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`, {
    headers: { Accept: 'application/json', Origin: origin, Referer: `${origin}/` },
    data: { method: 'password', identifier, password, csrf_token },
    maxRedirects: 0,
  });
  assert.ok(res.ok() || res.status() === 303);
  return { context, origin, page: await context.newPage() };
}

async function audit(page) {
  await page.addScriptTag({ path: axePath });
  assert.equal(await page.locator('html').getAttribute('dir'), 'rtl');
  const violations = await page.evaluate(async () =>
    (
      await window.axe.run(document, {
        runOnly: { type: 'tag', values: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'] },
      })
    ).violations.map((v) => v.id),
  );
  assert.deepEqual(violations, []);
}

(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  try {
    const customer = await login(browser, 'customer');
    const openGifts = async () => {
      await customer.page.getByRole('button', { name: 'رصيدي' }).click();
      await customer.page.getByRole('button', { name: 'أرصدة الهدايا' }).click();
      await customer.page.getByText('أرصدة هداياي').waitFor({ timeout: 30000 });
    };
    await customer.page.goto(`${customer.origin}/?account=1`);
    await openGifts();
    const [issued] = await Promise.all([
      customer.page.waitForResponse(r => new URL(r.url()).pathname.endsWith('/finance/gift-credits') && r.request().method() === 'POST'),
      customer.page.getByRole('button', { name: 'إصدار رصيد الهدية' }).click(),
    ]);
    assert.ok(issued.ok());
    const gift = await issued.json();
    assert.equal(gift.payerDebited, false);
    await customer.page.getByText(`رصيد هدية #${gift.id}`, { exact: true }).waitFor();
    await customer.page.reload();
    await customer.page.getByRole('button', { name: 'أرصدة الهدايا' }).click();
    const select = customer.page.getByRole('button', { name: `عرض هدية #${gift.id}` });
    await select.waitFor({ timeout: 30000 });
    await Promise.all([
      customer.page.waitForResponse(r => new URL(r.url()).pathname.endsWith(`/finance/gift-credits/${gift.id}`) && r.request().method() === 'GET'),
      select.click(),
    ]);
    await customer.page.getByText('بانتظار توثيق المستلم (لم يُخصم من المشتري)').waitFor();
    await audit(customer.page);
    await customer.page.getByRole('button', { name: 'العودة إلى أرصدة هداياي' }).click();
    await customer.page.getByRole('button', { name: `عرض هدية #${gift.id}` }).waitFor();
    console.log('PASS gift list recovery after reload, pending without debit, RTL and axe');
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
