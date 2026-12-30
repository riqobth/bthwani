// Verify Mobility (rides) screens across customer, captain, and operator.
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
  assert.ok(res.ok() || res.status() === 303, `${role} login failed: ${res.status()}`);
  const page = await context.newPage();
  const consoleErrors = [];
  const httpErrors = [];
  page.on('console', (msg) => {
    if (msg.type() === 'error') consoleErrors.push(msg.text());
  });
  page.on('response', async (response) => {
    const status = response.status();
    if (status >= 400) { const detail = response.request().method() === 'POST' && new URL(response.url()).pathname === '/rides/fare-estimate' ? ` body=${response.request().postData()} response=${await response.text().catch(() => '')}` : ''; httpErrors.push(`${status} ${response.request().method()} ${response.url()}${detail}`); }
  });
  return { context, origin, page, consoleErrors, httpErrors };
}

async function audit(page, label) {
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
      help: v.help,
      targets: v.nodes.slice(0, 5).map((n) => n.target.join(' ')),
    })),
  );
  return { label, dir, violations };
}

async function checkRole(browser, role, navigateAndWait) {
  const session = await login(browser, role);
  const entry = { role, url: '', dir: null, violations: [], consoleErrors: [], httpErrors: [], error: null };
  try {
    await navigateAndWait(session);
    entry.url = session.page.url();
    await session.page.waitForLoadState('networkidle', { timeout: 10000 }).catch(() => {});
    const result = await audit(session.page, role);
    entry.dir = result.dir;
    entry.violations = result.violations;
  } catch (err) {
    entry.url = session.page.url();
    entry.error = err.message;
  } finally {
    entry.consoleErrors = session.consoleErrors;
    entry.httpErrors = session.httpErrors;
    await session.context.close();
  }
  return entry;
}

(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  try {
    const results = [
      await checkRole(browser, 'customer', async ({ origin, page, consoleErrors }) => {
        await page.goto(`${origin}/?account=1`, { waitUntil: 'domcontentloaded' });
        await page.getByRole('button', { name: 'نقل الركاب' }).click({ timeout: 30000 });
        await page.getByText('العودة إلى إدارة الحساب').waitFor({ timeout: 30000 });
        await page.getByText('نقل الركاب').first().waitFor({ timeout: 30000 });
        const panel = page.getByTestId('customer-rides-panel');
        const addStop = panel.getByRole('button', { name: 'إضافة وقفة وسيطة واحدة (اختياري)' });
        await addStop.click();
        const stopAddress = panel.getByRole('textbox', { name: 'عنوان الوقفة الوسيطة' });
        await stopAddress.waitFor({ timeout: 10000 });
        await stopAddress.fill('Browser verification stop');
        await panel.getByRole('textbox', { name: 'عنوان الانطلاق' }).fill('Browser verification pickup');
        await panel.getByRole('textbox', { name: 'عنوان الوصول' }).fill('Browser verification destination');
        await panel.getByRole('textbox', { name: 'خط عرض الانطلاق (اختياري)' }).fill('15.3694');
        await panel.getByRole('textbox', { name: 'خط طول الانطلاق (اختياري)' }).fill('44.1910');
        await panel.getByRole('textbox', { name: 'خط عرض الوصول (اختياري)' }).fill('15.3994');
        await panel.getByRole('textbox', { name: 'خط طول الوصول (اختياري)' }).fill('44.1910');
        await panel.getByRole('textbox', { name: 'خط عرض الوقفة (اختياري)' }).fill('15.3844');
        await panel.getByRole('textbox', { name: 'خط طول الوقفة (اختياري)' }).fill('44.2050');
        const estimateRequest = page.waitForRequest(request => new URL(request.url()).pathname === '/rides/fare-estimate' && request.method() === 'POST', { timeout: 15000 });
        await panel.getByRole('button', { name: 'عرض تقدير الأجرة' }).click();
        const request = await estimateRequest;
        const body = request.postDataJSON();
        assert.equal(body.intermediateLatitude, 15.3844, 'estimate includes stop latitude');
        assert.equal(body.intermediateLongitude, 44.205, 'estimate includes stop longitude');
        await panel.getByText(/المسافة/).waitFor({ timeout: 15000 });
        await panel.getByText(/لا تُضاف رسوم انتظار تلقائية/).waitFor();
        await stopAddress.fill('Browser verification edited stop');
        await panel.getByText(/المسافة/).waitFor({ state: 'hidden', timeout: 5000 });
        await panel.getByRole('textbox', { name: 'خط عرض الوقفة (اختياري)' }).fill('15.3844');
        await panel.getByRole('textbox', { name: 'خط طول الوقفة (اختياري)' }).fill('44.2050');
        await panel.getByRole('button', { name: 'عرض تقدير الأجرة' }).click();
        await panel.getByText(/المسافة/).waitFor({ timeout: 15000 });
        let receipt;
        await page.route('**/mobility/rides', async route => {
          if (route.request().method() !== 'POST') return route.continue();
          const submitted = route.request().postDataJSON();
          assert.equal(submitted.intermediateStop.address, 'Browser verification edited stop');
          const response = await route.fetch();
          assert.equal(response.status(), 201, 'ride submission must succeed before dropping response');
          receipt = await response.json();
          await route.abort('failed');
        });
        await panel.getByRole('button', { name: 'طلب الرحلة', exact: true }).click();
        await panel.getByText('لم يتأكد إرسال الطلب. راجع سجل الرحلات قبل إعادة المحاولة.').waitFor({ timeout: 15000 });
        assert.ok(receipt?.id, 'server committed the ride before the response was lost');
        await page.unroute('**/mobility/rides');
        await page.reload({ waitUntil: 'domcontentloaded' });
        await page.getByText(`تم تأكيد طلب الرحلة #${receipt.id}.`).waitFor({ timeout: 30000 });
        await page.getByTestId(`customer-ride-${receipt.id}`).getByText(/Browser verification edited stop/).waitFor();
        assert.equal(receipt.intermediateStop.address, 'Browser verification edited stop');
        const recovered = page.getByTestId(`customer-ride-${receipt.id}`);
        await recovered.getByRole('button', { name: 'إلغاء الرحلة', exact: true }).click();
        await recovered.getByText('لن تُضاف رسوم إلغاء تلقائية.').waitFor();
        const cancellationAudit = await audit(page, 'customer cancellation');
        assert.equal(cancellationAudit.dir, 'rtl');
        assert.deepEqual(cancellationAudit.violations, []);
        await recovered.getByRole('button', { name: 'تأكيد إلغاء الرحلة' }).click();
        await recovered.getByText('ملغاة', { exact: true }).waitFor({ timeout: 15000 });
        // Chromium reports the deliberately aborted POST as a console error.
        const expectedAbort = consoleErrors.findIndex(message => message.includes('net::ERR_FAILED'));
        if (expectedAbort !== -1) consoleErrors.splice(expectedAbort, 1);

      }),
      await checkRole(browser, 'captain', async ({ origin, page }) => {
        await page.goto(`${origin}/`, { waitUntil: 'domcontentloaded' });
        const ridesBtn = page.getByRole('button', { name: 'الرحلات' });
        await ridesBtn.waitFor({ timeout: 30000 });
        await ridesBtn.click();
        await page.getByText('رحلات الركاب').waitFor({ timeout: 30000 });
        await page.getByText('تابع طلبات نقل الركاب ورحلاتك الحالية.').waitFor({ timeout: 15000 });
      }),
      await checkRole(browser, 'operator', async ({ origin, page }) => {
        const [response] = await Promise.all([
          page.waitForResponse((item) => new URL(item.url()).pathname === '/operator/mobility/rides' &&
            item.request().method() === 'GET', { timeout: 30000 }),
          page.goto(`${origin}/#/mobility`, { waitUntil: 'domcontentloaded' }),
        ]);
        assert.equal(response.status(), 200, 'Operator rides must load successfully');
        assert.ok(Array.isArray(await response.json()), 'Operator rides must return a list');
        await page.getByText('رحلات نقل الركاب المستقلة', { exact: true }).waitFor({ timeout: 30000 });
      }),
    ];

    let failed = false;
    for (const r of results) {
      const ok = !r.error && r.dir === 'rtl' && r.violations.length === 0 && r.httpErrors.length === 0 && r.consoleErrors.length === 0;
      if (!ok) failed = true;
      console.log(`${ok ? 'PASS' : 'FAIL'} mobility [${r.role}] url=${r.url} dir=${r.dir}`);
      if (r.error) console.log(`  ERROR: ${r.error}`);
      if (r.violations.length) {
        console.log(`  AXE (${r.violations.length}): ${JSON.stringify(r.violations)}`);
      }
      if (r.httpErrors.length) {
        console.log(`  HTTP (${r.httpErrors.length}): ${JSON.stringify(r.httpErrors)}`);
      }
      if (r.consoleErrors.length) {
        console.log(`  CONSOLE (${r.consoleErrors.length}): ${JSON.stringify(r.consoleErrors)}`);
      }
    }
    assert.equal(failed, false, 'One or more mobility browser checks failed');
  } finally {
    await browser.close();
  }
})().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
