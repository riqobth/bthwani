// Verify core screens across Customer, Merchant, Captain, and Operator.
// Checks Arabic RTL, zero WCAG 2.1 AA axe violations, console/network errors,
// and verifies public Customer API JSON responses do not leak Store-only stock fields.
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

const FORBIDDEN_PUBLIC_STOCK_FIELDS = new Set([
  'stockQty',
  'centralStockQty',
  'pickupStock',
  'availableBase',
  'centralAvailableBase',
  'maxBundles',
  'stockAttention',
  'stockId',
]);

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
  return { context, origin, page: await context.newPage() };
}

function findForbiddenKeys(value, currentPath = '$', hits = []) {
  if (value === null || typeof value !== 'object') return hits;
  if (Array.isArray(value)) {
    for (let i = 0; i < value.length; i += 1) {
      findForbiddenKeys(value[i], `${currentPath}[${i}]`, hits);
      if (hits.length >= 20) return hits;
    }
    return hits;
  }
  for (const [key, nested] of Object.entries(value)) {
    const nextPath = `${currentPath}.${key}`;
    if (FORBIDDEN_PUBLIC_STOCK_FIELDS.has(key)) {
      hits.push({ key, path: nextPath });
      if (hits.length >= 20) return hits;
    }
    findForbiddenKeys(nested, nextPath, hits);
    if (hits.length >= 20) return hits;
  }
  return hits;
}

async function checkPublicStockProjection(request, origin) {
  async function read(route) {
    const response = await request.get(`${origin}${route}`);
    assert.equal(response.status(), 200, `${route} must be available`);
    const body = await response.json();
    const hits = findForbiddenKeys(body);
    assert.deepEqual(hits, [], `${route} contains private stock fields`);
    return body;
  }

  const stores = await read('/public/stores');
  assert.ok(Array.isArray(stores) && stores.length > 0, 'A published synthetic Store is required');
  const id = stores[0].id;
  assert.ok(Number.isSafeInteger(id) && id > 0, 'Published Store must have a valid ID');
  const routes = [
    `/public/stores/${id}`,
    `/public/stores/${id}/items`,
    `/public/stores/${id}/variable-offers?after=0`,
    `/public/stores/${id}/popular-offers`,
    `/public/stores/${id}/related-stores`,
    `/public/stores/${id}/rating`,
  ];
  for (const route of routes) {
    const body = await read(route);
    if (route.endsWith('/items')) {
      assert.ok(Array.isArray(body) && body.length > 0, 'The synthetic Store must have published items');
    }
  }
  return ['/public/stores', ...routes];
}

async function waitForPageReady(page) {
  await page.waitForLoadState('domcontentloaded');
  try {
    await page.waitForLoadState('networkidle', { timeout: 15000 });
  } catch {
    // Some pages may keep polling or streaming; continue after timeout.
  }
  await page.waitForTimeout(1500);
}

async function audit(page, label, collector) {
  const dir = await page.locator('html').getAttribute('dir');
  const lang = await page.locator('html').getAttribute('lang');
  const bodyTextLen = await page.evaluate(() => (document.body?.innerText || '').trim().length);
  const title = await page.title();

  await page.addScriptTag({ path: axePath });
  const violations = await page.evaluate(async () =>
    (
      await window.axe.run(document, {
        runOnly: { type: 'tag', values: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'] },
      })
    ).violations.map((v) => ({
      id: v.id,
      impact: v.impact,
      help: v.help,
      nodes: v.nodes.slice(0, 5).map((n) => ({
        target: n.target,
        summary: (n.failureSummary || '').split('\n')[0],
      })),
    })),
  );

  const screenResult = {
    label,
    url: page.url(),
    title,
    dir,
    lang,
    bodyTextLen,
    rtlOk: dir === 'rtl',
    axeViolations: violations,
    consoleErrors: collector.consoleErrors.splice(0),
    pageErrors: collector.pageErrors.splice(0),
    httpErrors: collector.httpErrors.splice(0),
  };
  return screenResult;
}

function attachListeners(page) {
  const collector = {
    consoleErrors: [],
    pageErrors: [],
    httpErrors: [],
    expectedMissingJourney: false,
    policyDenials: null,
  };
  page.on('console', (msg) => {
    if (msg.type() === 'error') {
      const location = msg.location().url;
      if (collector.expectedMissingJourney && isMissingJourneyUrl(location) &&
          msg.text().includes('404 (Not Found)')) return;
      if (collector.policyDenials && isScopedPolicyUrl(location) &&
          msg.text().includes('403 (Forbidden)')) return;
      collector.consoleErrors.push(msg.text());
    }
  });
  page.on('pageerror', (err) => {
    collector.pageErrors.push(err.message);
  });
  page.on('response', (res) => {
    const status = res.status();
    const url = res.url();
    if (status === 404 && res.request().method() === 'GET' && isMissingJourneyUrl(url)) {
      collector.expectedMissingJourney = true;
      return;
    }
    if (collector.policyDenials && status === 403 && res.request().method() === 'GET' && isScopedPolicyUrl(url)) {
      collector.policyDenials.add(new URL(url).pathname);
      return;
    }
    if (status >= 400) {
      collector.httpErrors.push({ status, url });
    }
  });
  return collector;
}

function isScopedPolicyUrl(url) {
  try {
    const parsed = new URL(url);
    return parsed.hostname === 'operator.localhost' && !parsed.search &&
      (parsed.pathname === '/operator/captain-pay-policies' ||
       /^\/operator\/fleet\/vehicle-service-policies\/(ride|store|shopping|parcel)$/.test(parsed.pathname));
  } catch {
    return false;
  }
}

function isMissingJourneyUrl(url) {
  try {
    const parsed = new URL(url);
    return parsed.pathname === '/orders/checkout-journey' && !parsed.search &&
      parsed.hostname === 'customer.localhost';
  } catch {
    return false;
  }
}

async function runScreen(page, collector, label, url, options = {}) {
  await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 30000 });
  await waitForPageReady(page);
  if (options.afterLoad) {
    await options.afterLoad(page);
  }
  return audit(page, label, collector);
}

(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  const results = [];
  const contexts = [];
  try {
    // 1. Customer: home/store discovery + public stock leakage check
    const customer = await login(browser, 'customer');
    contexts.push(customer.context);
    const publicRoutes = await checkPublicStockProjection(customer.context.request, customer.origin);
    console.log(`PASS public stock projection: ${publicRoutes.join(', ')}`);
    const customerCollector = attachListeners(customer.page);
    results.push(await runScreen(customer.page, customerCollector, 'Customer: home/store discovery', `${customer.origin}/`));

    // 2. Merchant: catalog/inventory & finance agreements
    const merchant = await login(browser, 'merchant');
    contexts.push(merchant.context);
    const merchantCollector = attachListeners(merchant.page, null);
    results.push(await runScreen(merchant.page, merchantCollector, 'Merchant: catalog/inventory', `${merchant.origin}/?section=catalog`));
    results.push(await runScreen(merchant.page, merchantCollector, 'Merchant: finance agreements', `${merchant.origin}/?section=finance`));

    // 3. Captain: main missions/availability/shifts screen
    const captain = await login(browser, 'captain');
    contexts.push(captain.context);
    const captainCollector = attachListeners(captain.page, null);
    results.push(await runScreen(captain.page, captainCollector, 'Captain: missions/availability/shifts', `${captain.origin}/`));

    // 4. Operator: /#/geography, /#/ledger, /#/policies
    const operator = await login(browser, 'operator');
    contexts.push(operator.context);
    const operatorCollector = attachListeners(operator.page, null);
    results.push(await runScreen(operator.page, operatorCollector, 'Operator: geography', `${operator.origin}/#/geography`, {
      afterLoad: async (page) => {
        await page.keyboard.press('Control+k');
        const search = page.getByRole('combobox', { name: 'البحث في الأقسام والمتاجر والحملات وحالات الدعم' });
        assert.ok(await search.evaluate((element) => element === document.activeElement), 'Search shortcut must focus the input');
        await search.fill('نقل الركاب');
        await page.getByRole('option', { name: 'نقل الركاب', exact: true }).waitFor({ state: 'attached' });
        await search.press('ArrowDown');
        await search.press('Enter');
        await page.getByText('رحلات نقل الركاب المستقلة', { exact: true }).waitFor();
        await page.goto(`${operator.origin}/#/geography`, { waitUntil: 'domcontentloaded' });
        await page.getByText('إضافة مدينة موثقة تشغيليًا').waitFor();
        await waitForPageReady(page);
      },
    }));
    results.push(await runScreen(operator.page, operatorCollector, 'Operator: finance', `${operator.origin}/#/ledger`));
    operatorCollector.policyDenials = new Set();
    results.push(await runScreen(operator.page, operatorCollector, 'Operator: policy-center', `${operator.origin}/#/policies`, {
      afterLoad: async page => {
        await page.getByRole('button', {name:'تحديث السياسات'}).waitFor();
        const denied = operatorCollector.policyDenials.size;
        if (denied) {
          const messages = await page.getByText('لا تتوفر صلاحية عرض هذه القاعدة.').count();
          assert.ok(messages >= denied, 'Each denied policy must show its access state');
          console.log(`PASS scoped policy denial states: ${denied}`);
        }
      },
    }));
    operatorCollector.policyDenials = null;

    let hasFailure = false;
    for (const r of results) {
      const ok =
        r.rtlOk &&
        r.bodyTextLen > 0 &&
        r.axeViolations.length === 0 &&
        r.consoleErrors.length === 0 &&
        r.pageErrors.length === 0 &&
        r.httpErrors.length === 0;
      if (!ok) hasFailure = true;
      console.log(`\n[${ok ? 'PASS' : 'FAIL'}] ${r.label} (${r.url})`);
      console.log(`  dir=${r.dir} lang=${r.lang} bodyTextLen=${r.bodyTextLen} title=${JSON.stringify(r.title)}`);
      if (r.axeViolations.length > 0) {
        console.log(`  AXE_VIOLATIONS (${r.axeViolations.length}):`);
        for (const v of r.axeViolations) {
          console.log(`    - ${v.id} (${v.impact}): ${v.help}`);
          for (const n of v.nodes) {
            console.log(`      target=${JSON.stringify(n.target)} ${n.summary}`);
          }
        }
      }
      if (r.httpErrors.length > 0) {
        console.log(`  HTTP_ERRORS (${r.httpErrors.length}):`);
        for (const e of r.httpErrors) {
          console.log(`    - ${e.status} ${e.url}`);
        }
      }
      if (r.consoleErrors.length > 0) {
        console.log(`  CONSOLE_ERRORS (${r.consoleErrors.length}):`);
        for (const e of r.consoleErrors) {
          console.log(`    - ${e}`);
        }
      }
      if (r.pageErrors.length > 0) {
        console.log(`  PAGE_ERRORS (${r.pageErrors.length}):`);
        for (const e of r.pageErrors) {
          console.log(`    - ${e}`);
        }
      }
    }

    if (hasFailure) {
      console.log('\nOVERALL: FAIL');
      process.exitCode = 1;
    } else {
      console.log('\nOVERALL: PASS four-app core browser verification (RTL, axe WCAG 2.1 AA, public stock leakage, console/HTTP)');
    }
  } finally {
    await Promise.allSettled(contexts.map((c) => c.close()));
    await browser.close();
  }
})().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
