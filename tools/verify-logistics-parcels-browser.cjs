const { screenshotPath } = require('./browser-artifacts.cjs');
// Verify Logistics (parcels / «وصل لي») screens across customer, captain, and operator.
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
  let expectedPolicyRejection = false;
  let expectedPolicyConsoleError = false;
  page.on('console', (msg) => {
    if (msg.type() === 'error') {
      if (expectedPolicyConsoleError && msg.text().includes('400')) expectedPolicyConsoleError = false;
      else consoleErrors.push(msg.text());
    }
  });
  page.on('response', (response) => {
    const status = response.status();
    const expected = expectedPolicyRejection && status === 400 && response.request().method() === 'POST' &&
      response.url().includes('/operator/logistics/parcels/');
    if (expected) expectedPolicyRejection = false;
    else if (status >= 400) httpErrors.push(`${status} ${response.request().method()} ${response.url()}`);
  });
  return { context, origin, page, consoleErrors, httpErrors,
    allowNextPolicyRejection: () => { expectedPolicyRejection = true; expectedPolicyConsoleError = true; } };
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

async function publishFragileDenyingPolicy(browser) {
  const session = await login(browser, 'operator');
  try {
    await session.page.goto(`${session.origin}/#/logistics`, { waitUntil: 'domcontentloaded' });
    await session.page.getByRole('link', { name: 'شروط خدمة وصل لي', exact: true }).click();
    await session.page.getByRole('button', { name: 'إنشاء إصدار سياسة', exact: true }).waitFor({ timeout: 30000 });
    await session.page.getByRole('button', { name: 'إنشاء إصدار سياسة', exact: true }).click();
    await session.page.getByRole('checkbox', { name: 'وثائق', exact: true }).check();
    await session.page.getByRole('checkbox', { name: 'صغير', exact: true }).check();
    await session.page.locator('#parcel-policy-weight').fill('2');
    await session.page.getByRole('checkbox', { name: 'السماح بطلب شحن غرض قابل للكسر', exact: true }).uncheck();
    await session.page.getByRole('button', { name: 'مراجعة الإصدار', exact: true }).click();
    await session.page.getByRole('dialog', { name: 'تأكيد اعتماد سياسة وصل لي' }).waitFor();
    await session.page.getByRole('button', { name: 'تأكيد الاعتماد', exact: true }).click();
    await session.page.waitForTimeout(1500);
    const body = await session.page.locator('body').innerText();
    await session.page.screenshot({ path: screenshotPath('bthwani-parcel-policy-operator-result.png'), fullPage: true });
    assert.match(body, /تم اعتماد إصدار سياسة وصل لي رقم [0-9٠-٩]+\./, 'Operator policy was not published');
    console.log('PASS operator published parcel policy denying fragile requests');
  } finally {
    await session.context.close();
  }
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
    await publishFragileDenyingPolicy(browser);
    const results = [
      await checkRole(browser, 'customer', async ({ origin, page }) => {
        await page.goto(`${origin}/?account=1`, { waitUntil: 'domcontentloaded' });
        await page.getByRole('button', { name: 'وصل لي' }).click({ timeout: 30000 });
        await page.getByRole('button', { name: 'إدارة الحساب', exact: true }).waitFor({ timeout: 30000 });
        await page.getByText('وصل لي').first().waitFor({ timeout: 30000 });
        await page.getByTestId('customer-parcel-request-form').waitFor({ timeout: 30000 });
        assert.equal(await page.getByText('تذكير سلتك', { exact: true }).count(), 0,
          'Shopping basket reminders must not appear on the parcel request route');
        assert.equal(await page.getByText('طرود', { exact: true }).count(), 0, 'Customer copy must avoid the prohibited term');
        assert.equal(await page.getByRole('textbox', { name: 'خط العرض' }).count(), 0,
          'Manual coordinate inputs should stay tucked away until requested');
        for (const section of ['parcel-pickup-section', 'parcel-dropoff-section', 'parcel-details-section']) {
          await page.getByTestId(section).waitFor({ state: 'visible' });
        }
        const accessNotesToggle = page.getByRole('button', { name: 'إضافة تفاصيل وصول اختيارية', exact: true });
        assert.equal(await page.getByRole('textbox', { name: 'تفاصيل وصول الاستلام (اختياري)' }).count(), 0,
          'Optional access notes should not add visual clutter to the default request form');
        await accessNotesToggle.click();
        await page.getByRole('textbox', { name: 'تفاصيل وصول الاستلام (اختياري)' }).waitFor({ state: 'visible' });
        await page.getByRole('textbox', { name: 'تفاصيل وصول التسليم (اختياري)' }).waitFor({ state: 'visible' });
        await page.getByRole('button', { name: 'إخفاء تفاصيل الوصول الاختيارية', exact: true }).click();
        await page.setViewportSize({ width: 390, height: 844 });
        await page.evaluate(() => window.scrollTo(0, 0));
        const scrollViewport = page.getByTestId('delivery-board-scroll-with-floating-footer');
        const bottomNavigation = page.getByRole('button', { name: 'الرئيسية', exact: true }).last();
        await page.waitForFunction(() => {
          const scroll = document.querySelector('[data-testid="delivery-board-scroll-with-floating-footer"]');
          const nav = Array.from(document.querySelectorAll('[role="button"]')).find(el => el.getAttribute('aria-label') === 'الرئيسية');
          if (!scroll || !nav) return false;
          return scroll.getBoundingClientRect().bottom <= nav.getBoundingClientRect().top + 1;
        }, null, { timeout: 10000 });
        const contentReserved = await page.evaluate(([scrollNode, navNode]) =>
          scrollNode.getBoundingClientRect().bottom <= navNode.getBoundingClientRect().top + 1,
        [await scrollViewport.elementHandle(), await bottomNavigation.elementHandle()]);
        assert.equal(contentReserved, true, 'Scrollable content must end above the fixed mobile navigation');
        await page.screenshot({ path: screenshotPath('bthwani-parcel-request-mobile-top.png') });
        const submit = page.getByTestId('parcel-details-section').getByRole('button', { name: 'إرسال الطلب' });
        await submit.scrollIntoViewIfNeeded();
        const overlap = await page.evaluate(([submitNode, navNode]) => {
          const a = submitNode.getBoundingClientRect();
          const b = navNode.getBoundingClientRect();
          return a.left < b.right && a.right > b.left && a.top < b.bottom && a.bottom > b.top;
        }, [await submit.elementHandle(), await bottomNavigation.elementHandle()]);
        assert.equal(overlap, false, 'Parcel submit action must remain clear of the mobile navigation');
        await page.screenshot({ path: screenshotPath('bthwani-parcel-request-mobile-review.png') });

        const pickup = page.getByTestId('parcel-pickup-section');
        const dropoff = page.getByTestId('parcel-dropoff-section');
        const pickupArea = pickup.getByRole('button').filter({ hasText: / — / }).first();
        const dropoffArea = dropoff.getByRole('button').filter({ hasText: / — / }).first();
        if (await pickupArea.count()) await pickupArea.click();
        if (await dropoffArea.count()) await dropoffArea.click();
        await page.getByRole('textbox', { name: 'عنوان الاستلام' }).fill('مدخل الحي التجريبي');
        await page.getByRole('textbox', { name: 'عنوان التسليم' }).fill('مكتب الاستلام التجريبي');
        await page.getByRole('textbox', { name: 'اسم المستلم' }).fill('مستلم تجريبي');
        await page.getByRole('textbox', { name: 'ماذا تريد إرساله؟' }).fill('مستندات اختبار محلية');
        const syntheticPins = page.getByRole('button', { name: 'استخدام موقع تجريبي', exact: true });
        assert.equal(await syntheticPins.count(), 2, 'Pickup and dropoff each need an independent synthetic pin action');
        await syntheticPins.nth(0).click();
        await syntheticPins.nth(1).click();
        await submit.click();
        await page.getByText(/^تم تأكيد طلب وصل لي #/).waitFor({ timeout: 30000 });
        console.log('PASS customer submitted a lightweight synthetic request with two pins');
      }),
      await checkRole(browser, 'operator', async ({ origin, page, allowNextPolicyRejection }) => {
        await page.goto(`${origin}/#/logistics`, { waitUntil: 'domcontentloaded' });
        await page.getByText('طلبات وصل لي').waitFor({ timeout: 30000 });
        const row = page.locator('tr').filter({ hasText: 'مستندات اختبار محلية' }).first();
        await row.getByRole('button', { name: 'تسعير / تحديث' }).click();
        await page.getByRole('dialog').waitFor();
        const itemType = page.getByRole('combobox', { name: 'نوع الغرض' });
        await itemType.click();
        await itemType.press('Home');
        await itemType.press('Enter');
        const sizeClass = page.getByRole('combobox', { name: 'الحجم التقريبي' });
        await sizeClass.click();
        await sizeClass.press('Home');
        await sizeClass.press('Enter');
        await page.getByRole('textbox', { name: 'الوزن التقريبي بالكيلوجرام' }).fill('1');
        await page.getByRole('checkbox', { name: 'قابل للكسر', exact: true }).check();
        await page.getByRole('textbox', { name: 'قيمة عرض السعر بالوحدة الصغرى' }).fill('250');
        await page.getByRole('textbox', { name: 'عملة العرض' }).fill('YER');
        allowNextPolicyRejection();
        await page.getByRole('button', { name: 'حفظ التحديث' }).click();
        await page.getByText(/تحقق من السعر وتصنيف الغرض وفق سياسة وصل لي الحالية/).waitFor();
        await page.getByRole('checkbox', { name: 'قابل للكسر', exact: true }).uncheck();
        await page.getByRole('button', { name: 'حفظ التحديث' }).click();
        await row.getByText('تم التسعير').waitFor({ timeout: 30000 });
        await page.getByRole('dialog').waitFor({ state: 'hidden' });
        await row.getByRole('button', { name: 'تسعير / تحديث' }).click();
        await page.getByText(/التصنيف المثبت وفق السياسة رقم/).waitFor();
        assert.equal(await page.getByRole('combobox', { name: 'نوع الغرض' }).isDisabled(), true,
          'Committed cargo classification must remain read-only during later quote edits');
        await page.getByRole('button', { name: 'إلغاء' }).click();
        await page.getByRole('dialog').waitFor({ state: 'hidden' });
        console.log('PASS operator classified request and policy rejected fragile cargo before quote');
      }),
      await checkRole(browser, 'captain', async ({ origin, page }) => {
        await page.goto(`${origin}/`, { waitUntil: 'domcontentloaded' });
        const parcelsBtn = page.getByRole('button', { name: 'وصل لي' });
        await parcelsBtn.waitFor({ timeout: 30000 });
        await parcelsBtn.click();
        await page.getByText('اقبل طلبات وصل لي وحدث حالتها.').waitFor({ timeout: 30000 });
      }),
      await checkRole(browser, 'operator', async ({ origin, page }) => {
        await page.goto(`${origin}/#/logistics`, { waitUntil: 'domcontentloaded' });
        await page.getByText('طلبات وصل لي').waitFor({ timeout: 30000 });
      }),
    ];

    let failed = false;
    for (const r of results) {
      const ok = !r.error && r.dir === 'rtl' && r.violations.length === 0 && r.httpErrors.length === 0 && r.consoleErrors.length === 0;
      if (!ok) failed = true;
      console.log(`${ok ? 'PASS' : 'FAIL'} logistics [${r.role}] url=${r.url} dir=${r.dir}`);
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
    assert.equal(failed, false, 'One or more logistics browser checks failed');
  } finally {
    await browser.close();
  }
})().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
