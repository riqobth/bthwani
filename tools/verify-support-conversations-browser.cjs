// Verify Support & Conversations screens across Customer, Operator, and Merchant.
// Check Arabic RTL, zero WCAG 2.1 AA axe violations, console errors, and 4xx/5xx responses.
// Set BTHWANI_SUPPORT_REVIEW_AUTHORIZED=1 for a synthetic Operator with review access.
// Set BTHWANI_SUPPORT_WRITE_DEMO=1 to reply and resolve the seeded case in a fresh local profile.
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
  const consoleLocations = [];
  const pageErrors = [];
  const badResponses = [];
  page.on('console', (msg) => {
    if (msg.type() === 'error') {
      consoleErrors.push(msg.text());
      consoleLocations.push(msg.location().url);
    }
  });
  page.on('pageerror', (err) => pageErrors.push(err.message));
  page.on('response', (resp) => {
    if (resp.status() >= 400) badResponses.push({ status: resp.status(), url: resp.url() });
  });
  return { context, origin, page, consoleErrors, consoleLocations, pageErrors, badResponses };
}

function isResponsibilityQueue(url) {
  try {
    const parsed = new URL(url);
    return parsed.hostname === 'operator.localhost' && parsed.pathname === '/operator/support/responsibility-queue';
  } catch {
    return false;
  }
}

function isRestrictedResponsibilityRead(url) {
  if (isResponsibilityQueue(url)) return true;
  try {
    const parsed = new URL(url);
    return parsed.hostname === 'operator.localhost' &&
      /^\/operator\/support\/cases\/\d+\/responsibility$/.test(parsed.pathname);
  } catch {
    return false;
  }
}

function isMissingEscalation(url, caseId) {
  try {
    const parsed = new URL(url);
    return parsed.hostname === 'operator.localhost' &&
      parsed.pathname === `/operator/support/cases/${caseId}/escalation`;
  } catch {
    return false;
  }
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
  if (report.permissionEvidence) console.log(`  ${report.permissionEvidence}`);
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
  let resolvedCaseId;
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
      const [queueResponse] = await Promise.all([
        operator.page.waitForResponse((response) => isResponsibilityQueue(response.url()) &&
          response.request().method() === 'GET', { timeout: 30000 }),
        operator.page.goto(`${operator.origin}/#/support`, { waitUntil: 'networkidle' }),
      ]);
      await operator.page.getByText('حالات الدعم', { exact: true }).waitFor();
      const authorized = process.env.BTHWANI_SUPPORT_REVIEW_AUTHORIZED === '1';
      assert.equal(queueResponse.status(), authorized ? 200 : 403, 'Unexpected responsibility queue permission');
      const queue = operator.page.getByRole('region', { name: 'إحالات المراجعة المالية' });
      if (authorized) {
        assert.ok(Array.isArray((await queueResponse.json()).items));
        await queue.waitFor();
      } else {
        await queue.waitFor({ state: 'hidden' });
      }
      const [caseResponse] = await Promise.all([
        operator.page.waitForResponse((response) =>
          /^\/operator\/support\/cases\/\d+$/.test(new URL(response.url()).pathname) &&
          response.request().method() === 'GET', { timeout: 30000 }),
        (async () => {
          await operator.page.getByRole('button', { name: 'جميع الحالات' }).click();
          const row = operator.page.locator('.operator-case-row').filter({ hasText: 'مراجعة طلب التجربة المحلية' });
          await row.getByRole('button', { name: 'عرض التفاصيل' }).click();
        })(),
      ]);
      assert.equal(caseResponse.status(), 200, 'Operator must be able to read the selected support case');
      const caseId = (await caseResponse.json()).case?.id;
      assert.ok(Number.isSafeInteger(caseId), 'Support case read must return its record');
      await operator.page.getByText('تفاصيل حالة الدعم', { exact: true }).waitFor();
      if (process.env.BTHWANI_SUPPORT_WRITE_DEMO === '1') {
        assert.equal((await caseResponse.json()).case.state, 'open', 'Use a fresh local profile for the write journey');
        const reply = 'تمت مراجعة طلب التجربة المحلية.';
        const resolution = 'اكتملت مراجعة الطلب التجريبي.';
        await operator.page.getByRole('textbox', { name: 'الرد', exact: true }).fill(reply);
        const [replyResponse] = await Promise.all([
          operator.page.waitForResponse((r) => new URL(r.url()).pathname === `/operator/support/cases/${caseId}/replies` && r.request().method() === 'POST'),
          operator.page.getByRole('button', { name: 'إرسال الرد' }).click(),
        ]);
        assert.ok(replyResponse.ok(), 'Support reply must succeed');
        await operator.page.getByText(reply, { exact: true }).waitFor();
        await operator.page.getByRole('textbox', { name: 'سبب الحل' }).fill(resolution);
        await operator.page.getByRole('button', { name: 'حل الحالة', exact: true }).click();
        const [resolveResponse] = await Promise.all([
          operator.page.waitForResponse((r) => new URL(r.url()).pathname === `/operator/support/cases/${caseId}/resolve` && r.request().method() === 'POST'),
          operator.page.getByRole('button', { name: 'تأكيد', exact: true }).click(),
        ]);
        assert.ok(resolveResponse.ok(), 'Support resolution must succeed');
        await operator.page.getByText(resolution, { exact: false }).waitFor();
        resolvedCaseId = caseId;
      }
      await operator.page.getByRole('button', { name: 'العودة إلى الحالات' }).click();
      await operator.page.getByText('حالات الدعم', { exact: true }).waitFor();
      await operator.page.waitForTimeout(1500);
      const r = await audit(operator.page, 'operator-support');
      const missingEscalation = operator.badResponses.some((response) =>
        response.status === 404 && isMissingEscalation(response.url, caseId));
      if (missingEscalation) {
        for (let i = operator.badResponses.length - 1; i >= 0; i--) {
          const response = operator.badResponses[i];
          if (response.status === 404 && isMissingEscalation(response.url, caseId)) operator.badResponses.splice(i, 1);
        }
        for (let i = operator.consoleErrors.length - 1; i >= 0; i--) {
          if (isMissingEscalation(operator.consoleLocations[i], caseId) && operator.consoleErrors[i].includes('404 (Not Found)')) {
            operator.consoleErrors.splice(i, 1);
            operator.consoleLocations.splice(i, 1);
          }
        }
      }
      if (!authorized) {
        for (let i = operator.badResponses.length - 1; i >= 0; i--) {
          const response = operator.badResponses[i];
          if (response.status === 403 && isRestrictedResponsibilityRead(response.url)) operator.badResponses.splice(i, 1);
        }
        for (let i = operator.consoleErrors.length - 1; i >= 0; i--) {
          if (isRestrictedResponsibilityRead(operator.consoleLocations[i]) && operator.consoleErrors[i].includes('403 (Forbidden)')) {
            operator.consoleErrors.splice(i, 1);
            operator.consoleLocations.splice(i, 1);
          }
        }
      }
      const bodyText = await operator.page.locator('body').innerText();
      console.log(`operator-support snippet: ${bodyText.replace(/\s+/g, ' ').slice(0, 220)}`);
      results.push({ ...r, consoleErrors: operator.consoleErrors, pageErrors: operator.pageErrors, badResponses: operator.badResponses,
        permissionEvidence: authorized ? 'Authorized responsibility queue read verified' : 'Responsibility queue denied as expected; authorized queue not verified' });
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

    if (process.env.BTHWANI_SUPPORT_WRITE_DEMO === '1') {
      assert.ok(resolvedCaseId, 'Operator must resolve the synthetic case before customer readback');
      const readback = await login(b, 'customer');
      try {
        await readback.page.goto(`${readback.origin}/?account=1`, { waitUntil: 'networkidle' });
        await readback.page.getByText('تواصل معنا').first().click();
        await readback.page.getByLabel('رقم حالة الدعم').fill(String(resolvedCaseId));
        const [response] = await Promise.all([
          readback.page.waitForResponse((r) => new URL(r.url()).pathname === `/me/support/cases/${resolvedCaseId}` && r.request().method() === 'GET'),
          readback.page.getByRole('button', { name: 'فتح الحالة بالرقم' }).click(),
        ]);
        assert.ok(response.ok(), 'Customer must read the resolved case');
        const data = await response.json();
        assert.equal(data.case.state, 'resolved');
        assert.equal(data.case.resolution, 'اكتملت مراجعة الطلب التجريبي.');
        assert.ok(data.items.some((m) => m.body === 'تمت مراجعة طلب التجربة المحلية.' && m.role === 'operator'));
        await readback.page.getByText('تمت مراجعة طلب التجربة المحلية.', { exact: true }).waitFor();
        await readback.page.getByText(/سبب الحل.*اكتملت مراجعة الطلب التجريبي/).waitFor();
        assert.deepEqual(readback.pageErrors, []);
        assert.deepEqual(readback.badResponses, []);
        console.log('PASS synthetic support reply and resolution read back by Customer');
      } finally {
        await readback.context.close();
      }
    }

    // 3. Merchant Orders section
    const merchant = await login(b, 'merchant');
    try {
      await merchant.page.goto(`${merchant.origin}/?section=orders`, { waitUntil: 'networkidle' });
      await merchant.page.getByText('طلبات المتجر', { exact: true }).first().waitFor();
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
    else console.log('\nPASS support screens and configured permission checks (customer, operator, merchant)');
  } finally {
    await b.close();
  }
})().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
