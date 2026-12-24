const assert = require('node:assert/strict');
const { createInterface } = require('node:readline');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');

(async () => {
  const input = createInterface({ input: process.stdin });
  const lines = input[Symbol.asyncIterator]();
  const [origin, email, password, storeId, offerId] = JSON.parse((await lines.next()).value);
  const signal = async expected => {
    console.log(expected);
    assert.equal((await lines.next()).value, expected + '_DONE');
  };
  const browser = await launchBrowser();
  try {
    const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
    page.setDefaultTimeout(12000);
    await serveFixtureRole(page, origin, 'customer');
    const profile = url => url.origin === origin && url.pathname === '/public/stores/' + storeId;
    const confirm = page.getByRole('button', { name: 'تأكيد الطلب', exact: true });
    const paused = page.getByText('المتجر لا يستقبل طلبات جديدة حاليًا', { exact: true }).first();
    const total = page.getByText('الإجمالي 0.00 YER', { exact: true });
    const focus = () => page.evaluate(() => window.dispatchEvent(new Event('focus')));
    const waitForConfirm = async () => {
      await confirm.waitFor();
      for (let attempt = 0; attempt < 200; attempt++) {
        if (await confirm.isEnabled()) return;
        await page.waitForTimeout(50);
      }
      throw new Error('Checkout did not become available after a successful Store read');
    };
    let writes = 0;
    page.on('request', request => {
      if (request.method() === 'POST' && new URL(request.url()).pathname === '/orders') writes++;
    });
    await page.goto(origin + '/store/' + storeId);
    await page.getByRole('button', { name: 'حسابي', exact: true }).click();
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByText('دخول', { exact: true }).click();
    await page.getByText('تسجيل الخروج', { exact: true }).waitFor();
    await page.goto(origin + '/store/' + storeId);
    await page.getByTestId('market-offer-' + offerId).getByRole('button', { name: /^إضافة / }).click();
    await total.waitFor();
    await confirm.waitFor();
    await waitForConfirm();

    // The real periodic read must reflect an owner pause without navigation.
    await signal('PAUSE');
    await paused.waitFor({ timeout: 45000 });
    await total.waitFor();
    assert.ok(await confirm.isDisabled());
    await signal('REOPEN');
    await focus();
    await page.waitForFunction(() => !document.body.innerText.includes('المتجر لا يستقبل طلبات جديدة حاليًا'));
    await waitForConfirm();
    await total.waitFor();

    // Schedule changes use the same public projection as manual pauses.
    await signal('CLOSE_HOURS');
    await focus();
    await page.getByText('المتجر خارج ساعات العمل المحددة حاليًا', { exact: true }).waitFor();
    assert.ok(await confirm.isDisabled());
    await total.waitFor();
    await signal('OPEN_HOURS');
    await focus();
    await waitForConfirm();

    // A slow older success cannot overwrite a newer pause.
    let release, captured;
    const gate = new Promise(resolve => { release = resolve; });
    const received = new Promise(resolve => { captured = resolve; });
    await page.route(profile, async route => {
      const response = await route.fetch();
      captured();
      await gate;
      await route.fulfill({ response });
    }, { times: 1 });
    try {
      await focus();
      await received;
      await page.getByText('جارٍ التحقق من حالة المتجر. انتظر قبل تأكيد الطلب.', { exact: true }).waitFor();
      assert.ok(await confirm.isDisabled());
      await total.waitFor();
      await signal('PAUSE_AGAIN');
      await focus();
      await paused.waitFor();
      const response = page.waitForResponse(r => profile(new URL(r.url())));
      release();
      await (await response).finished();
      await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
      await paused.waitFor();
      assert.ok(await confirm.isDisabled());
    } finally {
      release();
    }

    await page.route(profile, route => route.fulfill({ status: 503, json: { error: 'unavailable' } }), { times: 1 });
    await focus();
    await page.getByText('تعذّر عرض المتجر.', { exact: true }).waitFor();
    assert.equal(await confirm.count(), 0);
    await signal('REOPEN_AGAIN');
    await page.getByRole('button', { name: 'إعادة المحاولة', exact: true }).press('Enter');
    await total.waitFor();
    await waitForConfirm();

    // Suspension removes the Store from the public projection.
    await signal('SUSPEND');
    await focus();
    await page.getByText('هذا المتجر غير متاح حاليًا.', { exact: true }).waitFor();
    assert.equal(await confirm.count(), 0);
    await page.getByRole('button', { name: 'إفراغ سلة المتجر غير المتاح', exact: true }).waitFor();
    await signal('RESTORE');
    await page.getByRole('button', { name: 'إعادة المحاولة', exact: true }).press('Enter');
    await total.waitFor();
    await waitForConfirm();
    assert.equal(writes, 0);
    console.log('PASS current customer Store availability, stale fencing, recovery and retained cart');
  } finally {
    input.close();
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
