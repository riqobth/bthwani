const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { randomUUID } = require('node:crypto');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');

async function run() {
  const [origin, email, password, payId, cancelId, otherEmail, otherPassword, legacyId, changedId,
    insufficientId, raceId] = JSON.parse(readFileSync(0, 'utf8'));
  assert.match(origin, /^http:\/\/127\.0\.0\.1:[0-9]+$/);
  assert.ok(Number.isSafeInteger(payId) && Number.isSafeInteger(cancelId) && payId !== cancelId);
  const browser = await launchBrowser();
  const coverage=new BrowserCoverage();
  try {
    const page = await browser.newPage({ viewport: { width: 430, height: 850 } });
    await serveFixtureRole(page, origin, 'customer');
    await coverage.start(page,'customer',origin);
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
    await page.getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).waitFor();
    const checkpoint = await page.evaluate(() => {
      const key = Object.keys(sessionStorage).find(k => k.startsWith('bthwani.customer.order-actions.v1.'));
      return key ? { key, value: JSON.parse(sessionStorage.getItem(key)) } : null;
    });
    assert.ok(checkpoint && checkpoint.value.commands.length === 1);
    await page.getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).click();
    await page.getByText('تعذّر التحقق من نتيجة الإجراء. أعد قراءة حالة الطلب قبل المتابعة.').waitFor();
    assert.equal(await page.getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).count(), 0);
    await coverage.checkpoint(page);await page.reload();
    await page.getByText('تعذّر التحقق من نتيجة الإجراء. أعد قراءة حالة الطلب قبل المتابعة.').waitFor();

    // A different account in the same tab cannot see the saved action or order.
    const switchAccount = async (nextEmail, nextPassword) => {
      await coverage.checkpoint(page);await page.goto(`${origin}/?account=1`);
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
    const attemptRead = `**/orders/${payId}/payment-attempts/*`;
    await page.route(attemptRead, route => route.fulfill({ status: 503, body: '{}' }));
    await page.unroute(readPath);
    await page.getByRole('button', { name: 'إعادة التحقق', exact: true }).click();
    await page.getByText('تعذّر التحقق من نتيجة الإجراء. أعد قراءة حالة الطلب قبل المتابعة.').waitFor();
    assert.equal(await page.getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).count(), 0);
    await page.unroute(attemptRead);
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

    // A failed attempt read cannot resolve a committed write. The existing
    // checkpoint shape also survives an upgrade with an unbound legacy hold.
    const legacy = await readOrder(legacyId);
    assert.equal(legacy.paymentStatus, 'held');
    const legacyCommand = { ...checkpoint.value.commands[0], orderId: legacyId, revision: legacy.revision,
      totalMinor: legacy.totalMinor, currency: legacy.currency, requestId: randomUUID() };
    await page.evaluate(({ key, value, command }) => {
      sessionStorage.setItem(key, JSON.stringify({ ...value, commands: [command] }));
    }, { ...checkpoint, command: legacyCommand });
    let legacyWrites = 0;
    await page.route(`**/orders/${legacyId}/pay`, route => { legacyWrites++; return route.abort('failed'); });
    await coverage.checkpoint(page);await page.reload();
    await page.getByText('لا يمكن ربط حالة الدفع بهذا الإجراء. راجع الإيصال أو تواصل مع الدعم. لن يُعاد إرسال الدفع.').waitFor();
    assert.equal(await page.getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).count(), 0);
    await coverage.checkpoint(page);await page.reload();
    await page.getByText('لا يمكن ربط حالة الدفع بهذا الإجراء. راجع الإيصال أو تواصل مع الدعم. لن يُعاد إرسال الدفع.').waitFor();
    await page.getByRole('button', { name: 'إغلاق متابعة الدفع' }).click();
    await page.getByRole('button', { name: 'أؤكد إغلاق المتابعة بعد المراجعة' }).click();
    await page.getByText('أُغلقت متابعة الدفع بعد مراجعة حالة الطلب.').waitFor();
    assert.equal(legacyWrites, 0);

    const recovery = id => page.getByTestId(`customer-order-recovery-${id}`);
    const startPay = async id => {
      await card(id).getByRole('button', { name: 'الدفع بالمحفظة', exact: true }).click();
      await card(id).getByRole('button', { name: /^تأكيد حجز/ }).click();
      await recovery(id).getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).waitFor();
    };
    const confirmCancel = async id => {
      await recovery(id).getByRole('button', { name: 'إلغاء الطلب وإيقاف الدفع' }).click();
      await recovery(id).getByRole('button', { name: 'أؤكد إلغاء الطلب وإيقاف الدفع' }).click();
    };

    // A lost pre-commit payment followed by a real insufficient-balance 409
    // remains recoverable through an explicitly confirmed cancellation.
    let insufficientWrites = 0, insufficientCancels = 0, retryStatus;
    let resolveRetry;
    const retryFinished = new Promise(resolve => { resolveRetry = resolve; });
    const insufficientKeys = [];
    await page.route(`**/orders/${insufficientId}/pay`, async route => {
      insufficientKeys.push(route.request().postDataJSON().requestId);
      if (++insufficientWrites === 1) return route.abort('failed');
      const result = await route.fetch();
      retryStatus = result.status(); resolveRetry();
      await route.fulfill({ response: result });
    });
    const insufficientRead = `**/orders/${insufficientId}?*`;
    await page.route(`**/orders/${insufficientId}/cancel`, async route => {
      insufficientCancels++;
      const result = await route.fetch();
      assert.equal(result.status(), 200);
      await page.route(insufficientRead, r => r.fulfill({ status: 503, body: '{}' }));
      await route.abort('failed');
    });
    await startPay(insufficientId);
    await recovery(insufficientId).getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).click();
    await retryFinished;
    assert.equal(retryStatus, 409);
    await recovery(insufficientId).getByRole('button', { name: 'إلغاء الطلب وإيقاف الدفع' }).waitFor();
    await confirmCancel(insufficientId);
    await recovery(insufficientId).getByText('تعذّر التحقق من نتيجة الإجراء. أعد قراءة حالة الطلب قبل المتابعة.').waitFor();
    await coverage.checkpoint(page);await page.reload();
    await recovery(insufficientId).getByText('تعذّر التحقق من نتيجة الإجراء. أعد قراءة حالة الطلب قبل المتابعة.').waitFor();
    await page.unroute(insufficientRead);
    await recovery(insufficientId).getByRole('button', { name: 'إعادة التحقق' }).click();
    await page.getByText(`حالة الطلب رقم ${insufficientId} ملغاة.`).waitFor();
    assert.equal(insufficientCancels, 1);
    assert.equal(insufficientWrites, 2);
    assert.equal(insufficientKeys[0], insufficientKeys[1]);
    assert.equal((await readOrder(insufficientId)).status, 'cancelled');

    // The original payment can arrive after the user chooses cancellation.
    // Commit it immediately before cancellation acquires the order lock.
    let delayed, raceCancels = 0;
    await page.route(`**/orders/${raceId}/pay`, async route => {
      const headers = await route.request().allHeaders();
      delete headers['content-length']; delete headers.host; delete headers.connection;
      delayed = { headers, body: route.request().postDataJSON() };
      await route.abort('failed');
    });
    await page.route(`**/orders/${raceId}/cancel`, async route => {
      raceCancels++;
      const late = await page.request.post(`${origin}/orders/${raceId}/pay`, { headers: delayed.headers, data: delayed.body });
      assert.equal(late.status(), 200);
      const result = await route.fetch();
      assert.equal(result.status(), 200);
      await route.abort('failed');
    });
    await startPay(raceId);
    await confirmCancel(raceId);
    await page.getByText(`حالة الطلب رقم ${raceId} ملغاة.`).waitFor();
    assert.equal(raceCancels, 1);
    assert.equal((await readOrder(raceId)).paymentStatus, 'released');
    const attempt = await page.request.get(`${origin}/orders/${raceId}/payment-attempts/${delayed.body.requestId}`);
    assert.equal(attempt.status(), 200);
    assert.equal((await attempt.json()).state, 'released');
    const afterCancel = await page.request.post(`${origin}/orders/${raceId}/pay`, { headers: delayed.headers, data: delayed.body });
    assert.equal(afterCancel.status(), 409);

    // A new revision observed after a lost pre-commit request requires review.
    let changedWrites = 0;
    const changedRead = `**/orders/${changedId}?*`;
    await page.route(`**/orders/${changedId}/pay`, async route => {
      changedWrites++;
      await page.route(changedRead, async read => {
        const response = await read.fetch();
        const order = await response.json();
        await read.fulfill({ response, json: { ...order, revision: String(Number(order.revision) + 1) } });
      });
      await route.abort('failed');
    });
    await card(changedId).getByRole('button', { name: 'الدفع بالمحفظة', exact: true }).click();
    await card(changedId).getByRole('button', { name: /^تأكيد حجز/ }).click();
    await page.getByText('تغيّرت تفاصيل الطلب. راجع الإيصال أو تواصل مع الدعم للتحقق من النتيجة.').waitFor();
    assert.equal(await page.getByRole('button', { name: 'إعادة إرسال الإجراء الأصلي' }).count(), 0);
    await coverage.checkpoint(page);await page.reload();
    await page.getByText('تغيّرت تفاصيل الطلب. راجع الإيصال أو تواصل مع الدعم للتحقق من النتيجة.').waitFor();
    await recovery(changedId).getByRole('button', { name: 'إلغاء الطلب وإيقاف الدفع' }).waitFor();
    assert.equal(await recovery(changedId).getByRole('button', { name: 'إغلاق متابعة الدفع' }).count(), 0);
    assert.equal(changedWrites, 1);
    await page.unroute(changedRead);
    console.log('Customer order action recovery browser passed');
  } finally {
    try{await coverage.finishAll();}finally{await browser.close();};
  }
}
run().catch(error => { console.error(error); process.exitCode = 1; });
