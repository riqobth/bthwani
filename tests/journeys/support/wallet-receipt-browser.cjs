const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');

let phase = 'startup';
(async () => {
  const [origin, owner, other, fixture] = JSON.parse(readFileSync(0, 'utf8'));
  assert.match(origin, /^http:\/\/(?:customer\.localhost|127\.0\.0\.1):[0-9]+$/);
  const browser = await launchBrowser();
  const coverage=new BrowserCoverage();
  try {
    const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
    await serveFixtureRole(page, origin, 'customer', { gateway: true });
    await coverage.start(page,'customer',origin);
    const login = async ([email, password]) => {
      await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(email);
      await page.getByLabel('كلمة المرور', { exact: true }).fill(password);
      await page.getByRole('button', { name: 'دخول', exact: true }).click();
      await page.getByText('إيصال شحن تجريبي', { exact: true }).waitFor();
    };
    const field = page.getByLabel('مرجع التحويل', { exact: true });
    const submit = () => page.getByRole('button', { name: 'عرض الإيصال', exact: true }).click();
    const routeMatches = url => url.pathname.startsWith('/me/wallet-topups/');
    const matchesReference = reference => response =>
      new URL(response.url()).pathname === '/me/wallet-topups/' + fixture.provider + '/' + reference;
    let interrupted = false;
    let requests = 0;
    await page.route(routeMatches, async route => {
      requests++;
      if (!interrupted) {
        interrupted = true;
        await route.abort('failed');
      } else await route.continue();
    });

    phase = 'owner login';
    await page.goto(origin + '/?account=1');
    await login(owner);
    phase = 'invalid reference and interrupted lookup';
    await field.fill('invalid');
    await submit();
    await page.getByText('أدخل مرجع تحويل صالحًا بصيغة UUID.', { exact: true }).waitFor();
    assert.equal(requests, 0);
    await field.fill(fixture.reference);
    await submit();
    await page.getByText('تعذّر تحميل الإيصال. أعد المحاولة.', { exact: true }).waitFor();
    assert.equal(await field.inputValue(), fixture.reference);
    assert.equal(requests, 1);

    phase = 'confirmed receipt retry';
    let response = page.waitForResponse(matchesReference(fixture.reference));
    await submit();
    assert.equal((await response).status(), 200);
    await page.getByText('تم تأكيد الشحن', { exact: true }).waitFor();
    await page.getByText('المرجع ' + fixture.reference, { exact: true }).waitFor();
    await page.getByText('مبلغ الشحن 2.50 YER', { exact: true }).waitFor();
    await page.getByText('رسوم المزود على المنصة 0.05 YER', { exact: true }).waitFor();
    assert.equal(await page.getByText('رقم القيد', { exact: false }).count(), 1);

    for (const [reference, label] of [
      [fixture.pendingReference, 'قيد الانتظار'],
      [fixture.failedReference, 'لم يكتمل التحويل'],
    ]) {
      phase = label;
      await field.fill(reference);
      assert.equal(await page.getByText('تم تأكيد الشحن', { exact: true }).count(), 0);
      response = page.waitForResponse(matchesReference(reference));
      await submit();
      assert.equal((await response).status(), 200);
      await page.getByText(label, { exact: true }).waitFor();
      assert.equal(await page.getByText('رقم القيد', { exact: false }).count(), 0);
    }

    phase = 'account switch and foreign denial';
    await page.getByRole('button', { name: 'تسجيل الخروج', exact: true }).click();
    await login(other);
    assert.equal(await field.inputValue(), '');
    assert.equal(await page.getByText('لم يكتمل التحويل', { exact: true }).count(), 0);
    await field.fill(fixture.reference);
    response = page.waitForResponse(matchesReference(fixture.reference));
    await submit();
    assert.equal((await response).status(), 404);
    await page.getByText('لم نعثر على إيصال لهذا المرجع في حسابك.', { exact: true }).waitFor();
    assert.equal(await page.getByText('تم تأكيد الشحن', { exact: true }).count(), 0);
    assert.equal(await page.getByText('مبلغ الشحن 2.50 YER', { exact: true }).count(), 0);
    console.log('PASS Customer receipt lookup, recovery, status and account isolation');
    await coverage.finish(page);await page.close();
  } finally {
    try{await coverage.finishAll();}finally{await browser.close();};
  }
})().catch(error => {
  console.error('FAIL Customer wallet receipt browser', phase, error);
  process.exitCode = 1;
});
