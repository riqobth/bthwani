const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
let stage = 'login';

(async () => {
  const [origin, customer, merchant, storeId, orderId, caseId, otherId] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  const releases = [];
  const signal = promise => Promise.race([promise, new Promise((_, reject) => {
    const timer = setTimeout(() => reject(new Error(`Timed out at ${stage}`)), 12000);
    timer.unref();
  })]);
  const button = (page, name) => page.getByRole('button', { name, exact: true });
  async function login(role, [email, password]) {
    const context = await browser.newContext({ viewport: { width: 1280, height: 850 } });
    const page = await context.newPage();
    await serveFixtureRole(page, origin, role);
    await page.goto(origin + (role === 'customer' ? '/?account=1' : '/'));
    await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(email);
    await page.getByLabel('كلمة المرور', { exact: true }).fill(password);
    await button(page, 'دخول').click();
    await button(page, role === 'customer' ? 'تسجيل الخروج' : 'نظرة عامة').waitFor();
    return { context, page };
  }
  try {
    const c = await login('customer', customer);
    const m = await login('merchant', merchant);
    const orders = await c.context.newPage();
    await serveFixtureRole(orders, origin, 'customer');
    await Promise.all([c.page.goto(`${origin}/?support=1`), orders.goto(`${origin}/?orders=1`)]);
    stage = 'support stale response';
    const support = c.page;
    await button(support, 'سجل إشعارات الدعم').click();
    const supportRow = support.getByRole('button', { name: new RegExp(`رد الدعم · حالة ${caseId}`) });
    await supportRow.waitFor();
    let release, start, finish, calls = 0;
    const held = new Promise(resolve => { release = resolve; });
    const started = new Promise(resolve => { start = resolve; });
    const finished = new Promise(resolve => { finish = resolve; });
    releases.push(release);
    const supportHistory = url => url.pathname === '/me/support/notification-history';
    await support.route(supportHistory, async route => {
      if (calls++ > 0) { await route.fulfill({ status: 503 }); return; }
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      start();
      await held;
      await route.fulfill({ response });
      finish();
    });
    await button(support, 'تحديث إشعارات الدعم').click();
    await signal(started);
    await button(support, 'تحديث إشعارات الدعم').click();
    await support.getByText('تعذّر تحميل إشعارات الدعم.', { exact: true }).waitFor();
    release();
    await signal(finished);
    await support.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
    assert.equal(await supportRow.count(), 0, 'obsolete support response stays hidden');
    await support.unroute(supportHistory);
    await button(support, 'تحديث إشعارات الدعم').click();
    await supportRow.waitFor();

    stage = 'support navigation supersedes a pending open';
    const casePath = url => url.pathname === `/me/support/cases/${caseId}`;
    let releaseCase, startedCase, finishedCase, acknowledgments = 0;
    const caseHeld = new Promise(resolve => { releaseCase = resolve; });
    const caseStarted = new Promise(resolve => { startedCase = resolve; });
    const caseFinished = new Promise(resolve => { finishedCase = resolve; });
    releases.push(releaseCase);
    support.on('request', request => {
      if (request.method() === 'POST' && /\/me\/support\/notifications\/\d+\/read$/.test(new URL(request.url()).pathname)) acknowledgments++;
    });
    await support.route(casePath, async route => {
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      startedCase();
      await caseHeld;
      await route.fulfill({ response });
      finishedCase();
    });
    await supportRow.click();
    await signal(caseStarted);
    await button(support, 'حالات الدعم').click();
    await support.getByLabel('رقم حالة الدعم', { exact: true }).fill(String(otherId));
    await button(support, 'فتح الحالة بالرقم').click();
    await support.getByText('Other synthetic support', { exact: true }).waitFor();
    releaseCase();
    await signal(caseFinished);
    await support.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
    assert.equal(acknowledgments, 0, 'superseded open cannot acknowledge');
    await support.getByText('Other synthetic support', { exact: true }).waitFor();
    await support.unroute(casePath);

    stage = 'support retry supersedes a pending open';
    const otherPath = url => url.pathname === `/me/support/cases/${otherId}`;
    await support.route(otherPath, route => route.fulfill({ status: 503 }));
    await button(support, 'تحديث حالات الدعم').click();
    await support.getByText('تعذّر تحميل حالات الدعم. أعد المحاولة.', { exact: true }).waitFor();
    await support.unroute(otherPath);
    let releaseRetry, startRetry, finishRetry;
    const retryHeld = new Promise(resolve => { releaseRetry = resolve; });
    const retryStarted = new Promise(resolve => { startRetry = resolve; });
    const retryFinished = new Promise(resolve => { finishRetry = resolve; });
    releases.push(releaseRetry);
    await support.route(casePath, async route => {
      const response = await route.fetch();
      startRetry();
      await retryHeld;
      await route.fulfill({ response });
      finishRetry();
    });
    await supportRow.click();
    await signal(retryStarted);
    await button(support, 'إعادة القراءة').click();
    await support.getByText('Other synthetic support', { exact: true }).waitFor();
    releaseRetry();
    await signal(retryFinished);
    await support.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
    assert.equal(acknowledgments, 0, 'retry supersedes the pending notification open');
    await support.getByText('Other synthetic support', { exact: true }).waitFor();
    await support.unroute(casePath);

    stage = 'denied case clears notification metadata';
    let releaseList, listStarted;
    const listHeld = new Promise(resolve => { releaseList = resolve; });
    const listRequested = new Promise(resolve => { listStarted = resolve; });
    releases.push(releaseList);
    await support.route(casePath, route => route.fulfill({ status: 404 }));
    await support.route(supportHistory, async route => {
      listStarted();
      await listHeld;
      await route.fulfill({ status: 503 });
    });
    await supportRow.click();
    await signal(listRequested);
    await support.getByText('تعذّر فتح حالة الدعم. أعد المحاولة.', { exact: true }).waitFor();
    assert.equal(await supportRow.count(), 0, 'denied case hides the previous notification immediately');
    releaseList();
    await support.getByText('تعذّر تحميل إشعارات الدعم.', { exact: true }).waitFor();
    await Promise.all([support.unroute(casePath), support.unroute(supportHistory)]);
    await button(support, 'تحديث إشعارات الدعم').click();
    await supportRow.waitFor();

    stage = 'pending support reply blocks notification navigation';
    let releaseReply, replyStarted;
    const replyHeld = new Promise(resolve => { releaseReply = resolve; });
    const replyRequested = new Promise(resolve => { replyStarted = resolve; });
    releases.push(releaseReply);
    const replyPath = url => url.pathname === `/me/support/cases/${otherId}/replies`;
    await support.route(replyPath, async route => {
      const response = await route.fetch();
      assert.equal(response.status(), 200);
      replyStarted();
      await replyHeld;
      await route.fulfill({ response });
    });
    await support.getByLabel('الرد', { exact: true }).fill('Synthetic follow-up');
    await button(support, 'إرسال الرد').click();
    await signal(replyRequested);
    assert.equal(await supportRow.isDisabled(), true, 'notification cannot switch cases during a reply');
    releaseReply();
    await support.getByText('سُجّل الرد.', { exact: true }).waitFor();
    await support.unroute(replyPath);

    stage = 'identity denial clears support details and drafts';
    await support.getByLabel('الرد', { exact: true }).fill('Private synthetic draft');
    await support.route(supportHistory, route => route.fulfill({ status: 403 }));
    await button(support, 'تحديث إشعارات الدعم').click();
    await support.getByText('تعذّر التحقق من صلاحية الدعم لهذا الحساب.', { exact: true }).waitFor();
    assert.equal(await support.getByText('Other synthetic support', { exact: true }).count(), 0);
    assert.equal(await support.getByLabel('الرد', { exact: true }).count(), 0);
    await support.unroute(supportHistory);
    await button(support, 'إعادة التحقق').click();
    await support.getByText('Other synthetic support', { exact: true }).waitFor();
    assert.equal(await support.getByLabel('الرد', { exact: true }).inputValue(), '');

    stage = 'case preflight identity denial locks support';
    await support.route(casePath, route => route.fulfill({ status: 403 }));
    await button(support, 'سجل إشعارات الدعم').click();
    await supportRow.waitFor();
    await supportRow.click();
    await support.getByText('تعذّر التحقق من صلاحية الدعم لهذا الحساب.', { exact: true }).waitFor();
    assert.equal(await support.getByText('Other synthetic support', { exact: true }).count(), 0);
    await support.unroute(casePath);
    await button(support, 'إعادة التحقق').click();
    await support.getByText('Other synthetic support', { exact: true }).waitFor();

    stage = 'order history reauthorization';
    const customerHistory = orders.getByTestId('order-notification-history');
    await button(orders, 'سجل إشعارات الرسائل').click();
    const customerRow = customerHistory.getByRole('button', { name: new RegExp(`طلب رقم ${orderId}`) });
    await customerRow.waitFor();
    await button(m.page, 'الإشعارات').click();
    await button(m.page, 'سجل إشعارات الرسائل').click();
    const merchantHistory = m.page.getByTestId('order-notification-history');
    const merchantRow = merchantHistory.getByRole('button', { name: new RegExp(`طلب رقم ${orderId}`) });
    await merchantRow.waitFor();
    const customerPath = url => url.pathname === '/me/order-message-history';
    const merchantPath = url => url.pathname === `/stores/${storeId}/order-message-history`;
    await Promise.all([orders.route(customerPath, route => route.fulfill({ status: 403 })),
      m.page.route(merchantPath, route => route.fulfill({ status: 404 }))]);
    // The open histories must reauthorize without requiring a manual refresh.
    await Promise.all([customerHistory.getByText('تعذّر تحميل سجل الإشعارات.', { exact: true }).waitFor({ timeout: 20000 }),
      merchantHistory.getByText('تعذّر تحميل سجل الإشعارات.', { exact: true }).waitFor({ timeout: 20000 })]);
    assert.equal(await customerRow.count(), 0);
    assert.equal(await merchantRow.count(), 0);
    await Promise.all([orders.unroute(customerPath), m.page.unroute(merchantPath)]);
    await Promise.all([button(customerHistory, 'تحديث السجل').click(), button(merchantHistory, 'تحديث السجل').click()]);
    await Promise.all([customerRow.waitFor(), merchantRow.waitFor()]);
    console.log('PASS support stale navigation, denied access, pending reply, Customer and Merchant history revocation and recovery');
  } finally {
    for (const release of releases) release();
    await browser.close();
  }
})().catch(error => { console.error(stage, error.message); process.exitCode = 1; });
