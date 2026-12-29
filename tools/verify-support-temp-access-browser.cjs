// Verify Operator temporary read-only support access grants panel (#53, #59).
// Checks rendering, listing grants, Arabic RTL, and zero WCAG 2.1 AA axe violations.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require(
  process.env.BTHWANI_PLAYWRIGHT_MODULE ||
    path.join(process.cwd(), '.git/bthwani-browser-tools/node_modules/playwright-core'),
);

const state = process.env.BTHWANI_SYNTHETIC_STATE;
const port = process.env.BTHWANI_PORT || '60279';
if (!state || !process.env.BTHWANI_AXE_PATH || !/^\d+$/.test(port)) {
  throw Error('Provide BTHWANI_SYNTHETIC_STATE, BTHWANI_AXE_PATH, and local BTHWANI_PORT');
}

async function login(browser, role) {
  const context = await browser.newContext({
    locale: 'ar',
    viewport: { width: 1440, height: 1000 },
  });
  const origin = `http://${role}.localhost:${port}`;
  const [identifier, password] = fs.readFileSync(`${state}/${role}.txt`, 'utf8').trim().split('\n');
  const flow = await (
    await context.request.get(`${origin}/self-service/login/browser`, {
      headers: { Accept: 'application/json' },
    })
  ).json();
  const csrf_token = flow.ui.nodes.find((n) => n.attributes.name === 'csrf_token').attributes.value;
  const res = await context.request.post(
    `${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,
    {
      headers: { Accept: 'application/json', Origin: origin, Referer: `${origin}/` },
      data: { method: 'password', identifier, password, csrf_token },
      maxRedirects: 0,
    },
  );
  assert.ok(res.ok() || res.status() === 303);
  return { context, origin, page: await context.newPage() };
}

async function audit(page) {
  await page.addScriptTag({ path: process.env.BTHWANI_AXE_PATH });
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
  const b = await chromium.launch({
    channel: 'chrome',
    args: ['--no-sandbox', '--no-proxy-server'],
  });
  try {
    const operator = await login(b, 'operator');
    await operator.page.goto(`${operator.origin}/#/support`);
    await operator.page
      .getByText('تصاريح الوصول المؤقت للدعم (قراءة فقط)')
      .waitFor({ timeout: 60000 });
    await operator.page.getByRole('button', { name: 'تحديث التصاريح' }).click();
    await operator.page.getByText('قراءة فقط').first().waitFor({ timeout: 30000 });
    await audit(operator.page);
    console.log('PASS support temp access panel, list, RTL and axe');
  } finally {
    await b.close();
  }
})().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
