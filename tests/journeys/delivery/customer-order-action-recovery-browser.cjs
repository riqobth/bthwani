const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');

async function run() {
  const [origin, email, password, payId, cancelId, otherEmail, otherPassword] = JSON.parse(readFileSync(0, 'utf8'));
  assert.match(origin, /^http:\/\/127\.0\.0\.1:[0-9]+$/);
  assert.ok(Number.isSafeInteger(payId) && Number.isSafeInteger(cancelId) && payId !== cancelId);
  const browser = await launchBrowser();
  try {
    const page = await browser.newPage({ viewport: { width: 430, height: 850 } });
    await serveFixtureRole(page, origin, 'customer');
    await page.goto(`${origin}/?account=1`);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    await page.getByRole('button', { name: 'طلباتي', exact: true }).click();
    const card = id => page.getByTestId(`customer-history-order-${id}`);
    await card(payId).waitFor();
    await card(cancelId).waitFor();
    const readOrder = async id => {
      const response = await page.request.get(`${origin}/orders/${id}`);
      assert.equal(response.status(), 200);
      return response.json();
    };

    // First the request never reaches the server. The retry commits, but its
    // response and the next read fail.
    const payPath = `**/orders/${payId}/pay`;
    const readPath = `**/orders/${payId}?*`;
    const requestIds = [];
    let payWrites = 0;
    await page.route(payPath, async route => {
      requestIds.push(route.request().postDataJSON().requestId);
      payWrites++;
      if (payWrites === 1) return route.abort('failed');
      const result = await route.fetch();
      assert.equal(result.status(), 200);
      await page.route(readPath, r => r.fulfill({ status: 503, body: '{}' }));
      await route.abort('failed');
    });
    await card(payId).getByRole('button', { name: 'الدفع بالمحفظة', exact: true }).click();
    await card(payId).getByRole('button', { name: /^تأكيد حجز/ }).click();
    await page.getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).click();
    await page.getByText('تعذّر التحقق من نتيجة الإجراء. أعد قراءة حالة الطلب قبل المتابعة.').waitFor();
    assert.equal(await page.getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).count(), 0);
    await page.reload();
    await page.getByText('تعذّر التحقق من نتيجة الإجراء. أعد قراءة حالة الطلب قبل المتابعة.').waitFor();

    // A different account in the same tab cannot see the saved action or order.
    const switchAccount = async (nextEmail, nextPassword) => {
      await page.goto(`${origin}/?account=1`);
      await page.getByRole('button', { name: 'تسجيل الخروج', exact: true }).click();
      await page.getByLabel('البريد الإلكتروني').fill(nextEmail);
      await page.getByLabel('كلمة المرور').fill(nextPassword);
      await page.getByRole('button', { name: 'دخول', exact: true }).click();
      await page.getByRole('button', { name: 'طلباتي', exact: true }).click();
    };
    await switchAccount(otherEmail, otherPassword);
    await page.getByText('لا توجد طلبات بعد.', { exact: true }).waitFor();
    assert.equal(await card(payId).count(), 0);
    assert.equal(await page.getByText('تعذّر التحقق من نتيجة الإجراء. أعد قراءة حالة الطلب قبل المتابعة.').count(), 0);
    assert.equal((await page.request.get(`${origin}/orders/${payId}`)).status(), 404);
    await switchAccount(email, password);
    await page.getByText('تعذّر التحقق من نتيجة الإجراء. أعد قراءة حالة الطلب قبل المتابعة.').waitFor();
    await page.unroute(readPath);
    await page.getByRole('button', { name: 'إعادة التحقق', exact: true }).click();
    await page.getByText(`حالة دفع الطلب رقم ${payId} مؤكدة.`).waitFor();
    assert.equal(payWrites, 2);
    assert.equal(requestIds[0], requestIds[1]);
    assert.equal((await readOrder(payId)).paymentStatus, 'held');

    // A paid cancellation commits and its response is lost. The order and
    // released hold must be recognized without submitting another cancel.
    let paidCancelWrites = 0;
    await page.route(`**/orders/${payId}/cancel`, async route => {
      paidCancelWrites++;
      const result = await route.fetch();
      assert.equal(result.status(), 200);
      await route.abort('failed');
    });
    await card(payId).getByRole('button', { name: 'إلغاء الطلب', exact: true }).click();
    await card(payId).getByRole('button', { name: 'تأكيد الإلغاء', exact: true }).click();
    await page.getByText(`حالة الطلب رقم ${payId} ملغاة.`).waitFor();
    assert.equal(paidCancelWrites, 1);
    const released = await readOrder(payId);
    assert.equal(released.status, 'cancelled');
    assert.equal(released.paymentStatus, 'released');

    // The server never receives this cancellation. Retry the same revision.
    let cancelWrites = 0;
    const revisions = [];
    await page.route(`**/orders/${cancelId}/cancel`, async route => {
      revisions.push(route.request().postDataJSON().revision);
      cancelWrites++;
      if (cancelWrites === 1) return route.abort('failed');
      return route.continue();
    });
    await card(cancelId).getByRole('button', { name: 'إلغاء الطلب', exact: true }).click();
    await card(cancelId).getByRole('button', { name: 'تأكيد الإلغاء', exact: true }).click();
    await page.getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).click();
    await page.getByText(`حالة الطلب رقم ${cancelId} ملغاة.`).waitFor();
    assert.equal(cancelWrites, 2);
    assert.equal(revisions[0], revisions[1]);
    assert.equal((await readOrder(cancelId)).status, 'cancelled');
    console.log('Customer order action recovery browser passed');
  } finally {
    await browser.close();
  }
}
run().catch(error => { console.error(error); process.exitCode = 1; });
