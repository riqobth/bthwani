// Verify Support & Conversations journeys across Customer, Operator, and Merchant.
// Check Arabic RTL, zero WCAG 2.1 AA axe violations, console errors, and 4xx/5xx responses.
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
  assert.ok(res.ok() || res.status() === 303, `${role} login failed with status ${res.status()}`);
  const page = await context.newPage();
  const consoleErrors = [];
  const pageErrors = [];
  const badResponses = [];
  page.on('console', (msg) => {
    if (msg.type() === 'error') consoleErrors.push(msg.text());
  });
  page.on('pageerror', (err) => pageErrors.push(err.message));
  page.on('response', (resp) => {
    if (resp.status() >= 400) badResponses.push({ status: resp.status(), url: resp.url() });
  });
  return { context, origin, page, consoleErrors, pageErrors, badResponses };
}

async function audit(page, label) {
  await page.addScriptTag({ path: axePath });
  const dir = await page.locator('html').getAttribute('dir');
  const axeResult = await page.evaluate(async () => {
    const res = await window.axe.run(document, {
      runOnly: { type: 'tag', values: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'] },
    });
    return res.violations.map((v) => ({
      id: v.id,
      impact: v.impact,
      nodes: v.nodes.slice(0, 10).map((n) => n.target.join(' ')),
    }));
  });
  return { label, url: page.url(), dir, violations: axeResult };
}

function printReport(report) {
  const status =
    report.dir === 'rtl' &&
    report.violations.length === 0 &&
    report.consoleErrors.length === 0 &&
    report.pageErrors.length === 0 &&
    report.badResponses.length === 0
      ? 'PASS'
      : 'FAIL';
  console.log(`\n[${status}] ${report.label} (${report.url}) dir=${report.dir}`);
  if (report.violations.length) {
    console.log(`  axe violations (${report.violations.length}):`);
    for (const v of report.violations) {
      console.log(`    - ${v.id} (${v.impact}): ${v.nodes.join(' | ')}`);
    }
  }
  if (report.consoleErrors.length) {
    console.log(`  console errors (${report.consoleErrors.length}):`);
    for (const e of report.consoleErrors) console.log(`    - ${e}`);
  }
  if (report.pageErrors.length) {
    console.log(`  page errors (${report.pageErrors.length}):`);
    for (const e of report.pageErrors) console.log(`    - ${e}`);
  }
  if (report.badResponses.length) {
    console.log(`  4xx/5xx responses (${report.badResponses.length}):`);
    for (const r of report.badResponses) console.log(`    - ${r.status} ${r.url}`);
  }
  return status === 'PASS';
}

(async () => {
  const b = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  const results = [];
  try {
    // 1. Customer Support screen
    const customer = await login(b, 'customer');
    try {
      await customer.page.goto(`${customer.origin}/?account=1`, { waitUntil: 'networkidle' });
      await customer.page.getByText('تواصل معنا').first().click();
      await customer.page.getByText(/دعم الطلبات|تابع حالات الدعم/).first().waitFor({ timeout: 30000 });
      await customer.page.waitForLoadState('networkidle').catch(() => {});
      await customer.page.waitForTimeout(1000);
      const r = await audit(customer.page, 'customer-support');
      results.push({ ...r, consoleErrors: customer.consoleErrors, pageErrors: customer.pageErrors, badResponses: customer.badResponses });
    } catch (e) {
      results.push({
        label: 'customer-support',
        url: customer.page.url(),
        dir: await customer.page.locator('html').getAttribute('dir').catch(() => 'unknown'),
        violations: [],
        consoleErrors: [...customer.consoleErrors, e.message],
        pageErrors: customer.pageErrors,
        badResponses: customer.badResponses,
      });
    } finally {
      await customer.context.close();
    }

    // 2. Operator Support page
    const operator = await login(b, 'operator');
    try {
      await operator.page.goto(`${operator.origin}/#/support`, { waitUntil: 'networkidle' });
      await operator.page.waitForTimeout(1500);
      const r = await audit(operator.page, 'operator-support');
      const bodyText = await operator.page.locator('body').innerText();
      console.log(`operator-support snippet: ${bodyText.replace(/\s+/g, ' ').slice(0, 220)}`);
      results.push({ ...r, consoleErrors: operator.consoleErrors, pageErrors: operator.pageErrors, badResponses: operator.badResponses });
    } catch (e) {
      results.push({
        label: 'operator-support',
        url: operator.page.url(),
        dir: await operator.page.locator('html').getAttribute('dir').catch(() => 'unknown'),
        violations: [],
        consoleErrors: [...operator.consoleErrors, e.message],
        pageErrors: operator.pageErrors,
        badResponses: operator.badResponses,
      });
    } finally {
      await operator.context.close();
    }

    // 3. Merchant Orders section
    const merchant = await login(b, 'merchant');
    try {
      await merchant.page.goto(`${merchant.origin}/?section=orders`, { waitUntil: 'networkidle' });
      await merchant.page.waitForTimeout(1500);
      const r = await audit(merchant.page, 'merchant-orders');
      const bodyText = await merchant.page.locator('body').innerText();
      console.log(`merchant-orders snippet: ${bodyText.replace(/\s+/g, ' ').slice(0, 220)}`);
      results.push({ ...r, consoleErrors: merchant.consoleErrors, pageErrors: merchant.pageErrors, badResponses: merchant.badResponses });
    } catch (e) {
      results.push({
        label: 'merchant-orders',
        url: merchant.page.url(),
        dir: await merchant.page.locator('html').getAttribute('dir').catch(() => 'unknown'),
        violations: [],
        consoleErrors: [...merchant.consoleErrors, e.message],
        pageErrors: merchant.pageErrors,
        badResponses: merchant.badResponses,
      });
    } finally {
      await merchant.context.close();
    }

    const allPass = results.map(printReport).every(Boolean);
    if (!allPass) process.exitCode = 1;
    else console.log('\nPASS support & conversations browser verification (customer, operator, merchant)');
  } finally {
    await b.close();
  }
})().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
