// Verify Global Shopping screens across customer, operator, and captain.
// Checks Arabic RTL, zero WCAG 2.1 AA axe violations, console errors, and 4xx/5xx responses.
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
  const page = await context.newPage();
  const consoleErrors = [], consoleWarnings = [], expectedPolicyConsole = [];
  const pageErrors = [];
  const httpErrors = [];
  page.on('console', (msg) => {
    if (msg.type() === 'error') {
      const loc = msg.location();
      const text = loc && loc.url ? `${msg.text()} (${loc.url})` : msg.text();
      if (text.includes('409 (Conflict)') && text.includes('/operator/shopping/group-candidates')) expectedPolicyConsole.push(text);
      else if (text.includes('[antd: List]') && text.includes('deprecated')) consoleWarnings.push(text);
      else consoleErrors.push(text);
    }
  });
  page.on('console', (msg) => { if (msg.type() === 'warning') consoleWarnings.push(msg.text()); });
  page.on('pageerror', (err) => {
    pageErrors.push(err.message);
  });
  page.on('response', (response) => {
    if (response.status() >= 400) {
      httpErrors.push({ status: response.status(), url: response.url() });
    }
  });
  return { context, origin, page, consoleErrors, consoleWarnings, expectedPolicyConsole, pageErrors, httpErrors };
}

async function audit(page) {
  await page.addScriptTag({ path: axePath });
  const dir = await page.locator('html').getAttribute('dir');
  const violations = await page.evaluate(async () =>
    (
      await window.axe.run(document, {
        runOnly: { type: 'tag', values: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'] },
      })
    ).violations.map((v) => ({
      id: v.id,
      impact: v.impact,
      targets: v.nodes.map((n) => n.target.join(' ')),
    })),
  );
  return { dir, violations };
}

function recordResult(results, role, screen, url, auditResult, session, extra = {}) {
  results.push({
    role,
    screen,
    url,
    dir: auditResult.dir,
    violations: auditResult.violations,
    consoleErrors: [...session.consoleErrors],
    pageErrors: [...session.pageErrors],
    httpErrors: [...session.httpErrors],
    consoleWarnings: [...session.consoleWarnings],
    expectedPolicyConsole: [...session.expectedPolicyConsole],
    ...extra,
  });
}

(async () => {
  const results = [];
  const b = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  try {
    // 1. Customer: global shopping screen via account links
    const customer = await login(b, 'customer');
    try {
      await customer.page.goto(`${customer.origin}/?account=1`);
      await customer.page.getByRole('button', { name: 'الشراء من المواقع العالمية' }).click();
      await customer.page.getByText('الشراء من المواقع العالمية').first().waitFor({ timeout: 30000 });
      await customer.page.waitForLoadState('networkidle').catch(() => {});
      const auditRes = await audit(customer.page);
      recordResult(results, 'customer', 'global-shopping', customer.page.url(), auditRes, customer);
    } catch (e) {
      results.push({
        role: 'customer',
        screen: 'global-shopping',
        url: customer.page.url(),
        error: e.message,
        consoleErrors: [...customer.consoleErrors],
        pageErrors: [...customer.pageErrors],
        httpErrors: [...customer.httpErrors],
      });
    } finally {
      await customer.context.close();
    }

    // 2. Operator: global shopping / shopping groups / sites panel at /#/global-shopping (via navigation)
    const operator = await login(b, 'operator');
    try {
      await operator.page.goto(`${operator.origin}/#/global-shopping`);
      await operator.page.getByText('الشراء من المواقع العالمية').locator('visible=true').first().waitFor({ timeout: 30000 }).catch(async () => {
        await operator.page.getByRole('menuitem', { name: /الشراء من المواقع العالمية/ }).click();
      });
      await operator.page.getByText('مواقع الشراء العالمية').first().waitFor({ timeout: 30000 }).catch(async () => {
        const navItem = operator.page.getByText('الشراء من المواقع العالمية').first();
        if (await navItem.isVisible().catch(() => false)) {
          await navItem.click();
        } else {
          await operator.page.getByRole('button', { name: /الشراء من المواقع العالمية/ }).first().click();
        }
      });
      await operator.page.getByText('مواقع الشراء العالمية').first().waitFor({ timeout: 30000 });
      await operator.page.getByRole('button', { name: 'تحديث الطلبات' }).waitFor({ timeout: 30000 });
      await operator.page.waitForLoadState('networkidle').catch(() => {});
      const groupsVisible = await operator.page
        .getByText('إسناد التسوق العالمي للتوصيل المحلي')
        .first()
        .isVisible()
        .catch(() => false);
      const candidateGateResponses = operator.httpErrors.filter(
        (entry) => entry.status === 409 && new URL(entry.url).pathname === '/operator/shopping/group-candidates',
      );
      if (candidateGateResponses.length) {
        await operator.page.getByText(
          'إسناد مجموعات التسوق غير مفعّل حاليًا. لا يمكن إرسال مجموعة حتى تفعيل سياسة تعيين المركبات.',
        ).waitFor({ timeout: 30000 });
      }
      const auditRes = await audit(operator.page);
      recordResult(results, 'operator', 'shopping-panel', operator.page.url(), auditRes, operator, {
        groupsVisible,
        policyGatedResponses: candidateGateResponses.length,
        httpErrors: operator.httpErrors.filter((entry) => !candidateGateResponses.includes(entry)),
      });
    } catch (e) {
      results.push({
        role: 'operator',
        screen: 'shopping-panel',
        url: operator.page.url(),
        error: e.message,
        consoleErrors: [...operator.consoleErrors],
        consoleWarnings: [...operator.consoleWarnings],
        expectedPolicyConsole: [...operator.expectedPolicyConsole],
        pageErrors: [...operator.pageErrors],
        httpErrors: [...operator.httpErrors],
      });
    } finally {
      await operator.context.close();
    }

    // 3. Captain: shopping delivery screen
    const captain = await login(b, 'captain');
    try {
      await captain.page.goto(`${captain.origin}/`);
      await captain.page.getByRole('button', { name: 'التسوق العالمي' }).click();
      await captain.page.getByText('مجموعات التسوق المحلي').first().waitFor({ timeout: 30000 });
      await captain.page.waitForLoadState('networkidle').catch(() => {});
      const auditRes = await audit(captain.page);
      recordResult(results, 'captain', 'shopping-groups', captain.page.url(), auditRes, captain);
    } catch (e) {
      results.push({
        role: 'captain',
        screen: 'shopping-groups',
        url: captain.page.url(),
        error: e.message,
        consoleErrors: [...captain.consoleErrors],
        consoleWarnings: [...captain.consoleWarnings],
        expectedPolicyConsole: [...captain.expectedPolicyConsole],
        pageErrors: [...captain.pageErrors],
        httpErrors: [...captain.httpErrors],
      });
    } finally {
      await captain.context.close();
    }

    console.log(JSON.stringify(results, null, 2));

    const failures = results.filter(
      (r) =>
        r.error ||
        r.dir !== 'rtl' ||
        (r.violations && r.violations.length > 0) ||
        r.consoleErrors.length > 0 ||
        r.pageErrors.length > 0 ||
        r.httpErrors.length > 0,
    );
    if (failures.length > 0) {
      console.error(`FAIL global shopping browser verification (${failures.length}/${results.length} screens had issues)`);
      process.exitCode = 1;
    } else {
      console.log('PASS global shopping browser verification across customer, operator, and captain');
    }
  } finally {
    await b.close();
  }
})().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
