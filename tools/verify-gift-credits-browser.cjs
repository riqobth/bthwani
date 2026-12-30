// Verify Customer wallet gift credits panel on customer.localhost.
// Check issuing/looking up a gift credit, Arabic RTL, and zero WCAG 2.1 AA axe violations.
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
  const b = await chromium.launch({ channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server'] });
  try {
    const customer = await login(b, 'customer');
    await customer.page.goto(`${customer.origin}/?account=1`);
    await customer.page.getByRole('button', { name: 'رصيدي' }).click();
    await customer.page.getByRole('button', { name: 'أرصدة الهدايا' }).click();
    await customer.page.getByText('إصدار رصيد هدية').waitFor({ timeout: 30000 });
    await customer.page.getByText(/لا تنطبق الخصومات العامة/).waitFor({ timeout: 10000 });
    await audit(customer.page);

    if (process.env.GIFT_CREDIT_ID) {
      await customer.page.getByLabel('رقم رصيد الهدية').fill(String(process.env.GIFT_CREDIT_ID));
      await customer.page.getByRole('button', { name: 'عرض رصيد الهدية' }).click();
      await customer.page.getByText(`رصيد هدية #${process.env.GIFT_CREDIT_ID}`).waitFor({ timeout: 30000 });
    } else {
      const shouldConfirm = process.env.BTHWANI_GIFT_CONFIRM_DEMO === '1';
      const recipient = process.env.GIFT_RECIPIENT_ID;
      if (shouldConfirm) {
        assert.match(recipient || '', /^[1-9][0-9]*$/, 'Provide a registered synthetic recipient ID');
        await customer.page.getByLabel('معرّف المستلم (اختياري)').fill(recipient);
      }
      await customer.page.getByLabel('قيمة الهدية (الوحدة الصغرى)').fill(
        shouldConfirm ? '1000' : '15000',
      );
      const [issuance] = await Promise.all([
        customer.page.waitForResponse((r) => new URL(r.url()).pathname.endsWith('/finance/gift-credits') && r.request().method() === 'POST'),
        customer.page.getByRole('button', { name: 'إصدار رصيد الهدية' }).click(),
      ]);
      assert.ok(issuance.ok(), 'Issuance must succeed');
      const pending = await issuance.json();
      assert.equal(pending.state, 'pending_recipient_verification');
      assert.equal(pending.payerDebited, false);
      await customer.page.getByText('تم تأكيد نتيجة العملية وتحديث بيانات الهدية.').waitFor({ timeout: 30000 });
      if (shouldConfirm) {
        assert.equal(pending.recipientPersonId, Number(recipient));
        let accepted;
        let acceptedRequest;
        const confirmRoute = '**/finance/gift-credits/*/verify-recipient';
        await customer.page.route(confirmRoute, async (route) => {
          try {
            const response = await route.fetch({ timeout: 15000 });
            accepted = { ok: response.ok(), gift: await response.json() };
            acceptedRequest = route.request().postDataJSON();
          } finally {
            await route.abort('failed').catch(() => {});
          }
        }, { times: 1 });
        const confirm = customer.page.getByRole('button', { name: 'تأكيد الدفع وتفعيل الهدية' });
        await confirm.click();
        await customer.page.getByText('تعذّر تأكيد نتيجة العملية. استعد النتيجة باستخدام إعادة المحاولة.').waitFor();
        assert.equal(accepted?.ok, true, 'First confirmation must reach Finance');

        // A second tab must observe and then release the same checkpoint.
        const second = await customer.context.newPage();
        await second.goto(`${customer.origin}/?account=1`);
        await second.getByRole('button', { name: 'رصيدي' }).click();
        await second.getByRole('button', { name: 'أرصدة الهدايا' }).click();
        await second.getByRole('button', { name: 'استعادة نتيجة العملية' }).waitFor();

        await customer.page.getByRole('button', { name: 'العودة إلى رصيدي' }).click();
        await customer.page.reload();
        await customer.page.getByRole('button', { name: 'أرصدة الهدايا' }).click();
        const recover = customer.page.getByRole('button', { name: 'استعادة نتيجة العملية' });
        await recover.waitFor();
        const [response] = await Promise.all([
          customer.page.waitForResponse((r) => /\/finance\/gift-credits\/\d+\/verify-recipient$/.test(new URL(r.url()).pathname) && r.request().method() === 'POST'),
          recover.click(),
        ]);
        assert.ok(response.ok(), 'Payer confirmation replay must succeed');
        const gift = await response.json();
        assert.deepEqual(response.request().postDataJSON(), acceptedRequest);
        assert.deepEqual(gift, accepted.gift);
        assert.equal(gift.state, 'active');
        assert.equal(gift.payerDebited, true);
        assert.equal(gift.recipientPersonId, Number(recipient));
        await customer.page.getByText('نشط وجاهز للاستخدام').waitFor();
        await second.getByRole('button', { name: 'استعادة نتيجة العملية' }).waitFor({ state: 'hidden' });
        await second.close();
      }
    }

    await customer.page.getByText('بدون انتهاء تلقائي').waitFor({ timeout: 10000 });
    await audit(customer.page);
    console.log('PASS gift credits panel issue/lookup, RTL, and axe');
  } finally {
    await b.close();
  }
})().catch((e) => {
  console.error(e.message);
  process.exitCode = 1;
});
