// Verify Operator loyalty points & campaign budget panel and Customer loyalty card.
// Checks Arabic RTL and axe WCAG 2.1 AA on each visited role.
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
  throw Error('Provide BTHWANI_SYNTHETIC_STATE, BTHWANI_AXE_PATH, and numeric BTHWANI_PORT');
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
  const b = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  try {
    const customer = await login(b, 'customer');
    await customer.page.goto(`${customer.origin}/?account=1`);
    await customer.page.getByRole('button', { name: 'رصيدي' }).click();
    let requestedCurrentAccount = false;
    await customer.page.route('**/promotions/loyalty/my-accounts*', async (route) => {
      requestedCurrentAccount = new URL(route.request().url()).searchParams.get('personId') === null;
      await route.abort('failed');
    }, { times: 1 });
    await customer.page.getByRole('button', { name: 'نقاط الولاء' }).click();
    const loyaltyCard = customer.page.getByTestId('customer-loyalty-card');
    await loyaltyCard.waitFor({ timeout: 60000 });
    await loyaltyCard.getByText('تعذّر تحميل أرصدة نقاط الولاء.').waitFor({ timeout: 30000 });
    assert.equal(requestedCurrentAccount, true);
    await loyaltyCard.getByRole('button', { name: 'إعادة المحاولة' }).click();
    const storeLabel = loyaltyCard.getByText(/^برنامج المتجر #\d+$/).first();
    await storeLabel.waitFor({ timeout: 30000 });
    const storeId = Number((await storeLabel.textContent()).match(/#(\d+)/)[1]);
    await loyaltyCard.getByText(/الرصيد المتاح: [1-9]\d* نقطة/).first().waitFor();
    await audit(customer.page);

    const operator = await login(b, 'operator');
    await operator.page.goto(`${operator.origin}/#/promotions`);
    await operator.page.getByText('نقاط الولاء وسقوف ميزانية الحملات').waitFor({ timeout: 60000 });
    await operator.page.getByLabel('نطاق البرنامج').click();
    await operator.page.getByText('متجر محدد (store)').click();
    await operator.page.getByLabel('معرّف الشخص').fill('7101');
    await operator.page.getByLabel('معرّف المتجر').fill(String(storeId));
    await operator.page.getByRole('button', { name: 'استعلام عن رصيد النقاط' }).click();
    await operator.page.getByText(/[1-9]\d* نقطة/, { exact: true }).waitFor({ timeout: 30000 });
    await operator.page.getByText('مراجعات الولاء المعلقة').waitFor();
    if (process.env.VERIFY_BUDGET_MUTATION === '1') {
      await operator.page.getByRole('button', { name: 'حجز المبلغ' }).click();
      await operator.page.getByText('المتبقي المتاح').waitFor({ timeout: 30000 });
      await operator.page.getByLabel('إجراء الميزانية').click();
      await operator.page.getByText('تحرير ميزانية (release)').click();
      await operator.page.getByRole('button', { name: 'تحرير المبلغ' }).click();
      await operator.page.getByText('المتبقي المتاح').waitFor({ timeout: 30000 });
    }
    await audit(operator.page);

    console.log('PASS loyalty points, campaign budget, RTL and axe');
  } finally {
    await b.close();
  }
})().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
