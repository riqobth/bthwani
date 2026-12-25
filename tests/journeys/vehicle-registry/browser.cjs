const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const net = require('node:net');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openOperatorSection, operatorLogout } = require('../_shared/operator-navigation.cjs');

async function verify() {
  const [origin, captain, operator, controlSocket] = JSON.parse(readFileSync(0, 'utf8'));
  const control = command => new Promise((resolve, reject) => {
    assert.ok(['revoke-registry', 'restore-registry', 'suspend-operator', 'restore-operator'].includes(command));
    const socket = net.createConnection({ path: controlSocket });
    let reply = '';
    socket.setTimeout(15000, () => socket.destroy(new Error('Fixture control timed out')));
    socket.on('connect', () => socket.end(command + '\n'));
    socket.on('data', data => { reply += data.toString('ascii'); });
    socket.on('error', reject);
    socket.on('end', () => reply === 'ok\n' ? resolve() : reject(new Error('Fixture control rejected ' + command)));
  });
  const browser = await launchBrowser();
  const coverage=new BrowserCoverage();
  const open = async (role, credentials) => {
    const context = await browser.newContext({ viewport: role === 'captain' ? { width: 390, height: 850 } : { width: 1280, height: 850 } });
    const page = await context.newPage();
    await serveFixtureRole(page, origin, role);
    await coverage.start(page,role,origin);
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(credentials[0]);
    await page.getByLabel('كلمة المرور', { exact: true }).fill(credentials[1]);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    return page;
  };
  const button = (page, name) => page.getByRole('button', { name, exact: true });
  let op;
  let stage = 'registration';
  const fleetResponses = [];
  try {
    const cap = await open('captain', captain);
    await button(cap, 'المزيد').click();
    await button(cap, 'المركبة').click();
    const registry = cap.getByTestId('captain-vehicle-registry');
    await registry.getByText('لم تسجّل أي مركبة بعد.', { exact: true }).waitFor();
    await registry.getByRole('button', { name: 'تسجيل مركبة أخرى' }).click();
    await registry.getByLabel('رقم اللوحة').fill('REGISTRY-1');
    await registry.getByLabel('الشركة والموديل').fill('Honda 2024');
    await registry.getByLabel('اللون').fill('أحمر');
    const attempts = [];
    let receipt;
    await cap.route(u => u.pathname === '/captain/vehicle-registry', async route => {
      if (route.request().method() !== 'POST') return route.continue();
      attempts.push(route.request().postDataJSON());
      if (attempts.length === 1) {
        const response = await route.fetch();
        assert.equal(response.status(), 200);
        receipt = await response.json();
        return route.abort();
      }
      return route.continue();
    });
    await registry.getByRole('button', { name: 'حفظ البيانات' }).click();
    await registry.getByText('توجد محاولة لم تتأكد نتيجتها.').waitFor();
    await coverage.checkpoint(cap);await cap.reload();
    await registry.getByText('توجد محاولة لم تتأكد نتيجتها.').waitFor();
    const replay = cap.waitForResponse(r => new URL(r.url()).pathname === '/captain/vehicle-registry' && r.request().method() === 'POST');
    await registry.getByRole('button', { name: 'إعادة إرسال الطلب نفسه' }).click();
    const replayResponse = await replay;
    assert.equal(replayResponse.status(), 200);
    assert.deepEqual(await replayResponse.json(), receipt);
    assert.deepEqual(attempts[0], attempts[1]);
    await registry.getByText('REGISTRY-1', { exact: false }).waitFor();

    op = await open('operator', operator);
    op.on('response', response => {
      const path = new URL(response.url()).pathname;
      if (path.startsWith('/operator/fleet/') || path === '/me') fleetResponses.push([path, response.status()]);
    });
    await openOperatorSection(op, 'الأسطول والمركبات');
    const review = op.getByTestId('operator-vehicle-registry');
    await review.getByText('REGISTRY-1', { exact: false }).waitFor();
    await review.getByRole('button', { name: 'مراجعة الهوية' }).click();
    const dialog = op.getByRole('dialog');
    await dialog.getByRole('combobox').nth(1).click();
    await op.getByText('Synthetic registry', { exact: true }).click();
    await dialog.getByLabel('مرجع الهوية في المصدر').fill('SYNTHETIC1');
    const reviews = [];
    let reviewed;
    await op.route(u => /\/operator\/fleet\/vehicle-registry\/\d+\/review$/.test(u.pathname), async route => {
      reviews.push(route.request().postDataJSON());
      if (reviews.length === 1) {
        const response = await route.fetch();
        assert.equal(response.status(), 200);
        reviewed = await response.json();
        return route.abort();
      }
      return route.continue();
    });
    await dialog.getByRole('button', { name: 'تأكيد المراجعة' }).click();
    await dialog.getByText('توجد مراجعة لم تتأكد نتيجتها. أعد إرسال الطلب نفسه.').waitFor();
    await coverage.checkpoint(op);await op.reload();
    await openOperatorSection(op, 'الأسطول والمركبات');
    await dialog.getByText('توجد مراجعة لم تتأكد نتيجتها. أعد إرسال الطلب نفسه.').waitFor();
    await dialog.getByLabel('مرجع الهوية نفسه').fill('SYNTHETIC1');
    const reviewReplay = op.waitForResponse(r => /\/operator\/fleet\/vehicle-registry\/\d+\/review$/.test(new URL(r.url()).pathname) && r.request().method() === 'POST');
    await dialog.getByRole('button', { name: 'إعادة إرسال الطلب نفسه' }).click();
    const reviewedResponse = await reviewReplay;
    assert.equal(reviewedResponse.status(), 200);
    assert.deepEqual(await reviewedResponse.json(), reviewed);
    assert.deepEqual(reviews[0], reviews[1]);
    await review.getByText('تم التحقق', { exact: true }).waitFor();

    await button(cap, 'تحديث السجل').click();
    await registry.getByText('تم التحقق', { exact: true }).waitFor();
    const selection = cap.waitForResponse(r => new URL(r.url()).pathname === '/captain/vehicle-registry/selection' && r.request().method() === 'PUT');
    await registry.getByRole('button', { name: 'اختيار كمفضلة' }).click();
    assert.equal((await selection).status(), 200);
    await registry.getByText('المفضلة', { exact: true }).waitFor();
    const denyRead = route => route.fulfill({ status: 403, json: { error: 'forbidden' } });
    await cap.route(u => u.pathname === '/captain/vehicle-registry', denyRead, { times: 1 });
    await registry.getByRole('button', { name: 'تحديث السجل' }).click();
    await registry.getByText('تعذّر تحميل سجل المركبات أو استعادة الطلب المعلق. أعد المحاولة.', { exact: true }).waitFor();
    assert.equal(await registry.getByText('REGISTRY-1', { exact: false }).count(), 0, 'denied read clears private vehicle data');
    await registry.getByRole('button', { name: 'تحديث السجل' }).click();
    await registry.getByText('REGISTRY-1', { exact: false }).waitFor();

    // A loading icon must not change the refresh control's accessible name.
    // Hold a real read long enough to inspect the control while it is loading.
    stage = 'accessible refresh name';
    let releaseRefresh;
    const heldRefresh = new Promise(resolve => { releaseRefresh = resolve; });
    await op.route(u => u.pathname === '/operator/fleet/vehicle-registry', async route => {
      await heldRefresh;
      return route.continue();
    }, { times: 1 });
    const refreshRequest = op.waitForRequest(r => new URL(r.url()).pathname === '/operator/fleet/vehicle-registry' && r.method() === 'GET');
    const refreshResponse = op.waitForResponse(r => new URL(r.url()).pathname === '/operator/fleet/vehicle-registry' && r.request().method() === 'GET');
    const refresh = review.getByRole('button', { name: 'تحديث السجل', exact: true });
    const refreshing = Promise.all([refreshResponse, refreshRequest, refresh.click()]);
    void refreshing.catch(() => {});
    try {
      await refreshRequest;
      await review.locator('button.ant-btn-loading').waitFor();
      assert.equal(await refresh.count(), 1, 'refresh keeps its accessible name while loading');
    } finally { releaseRefresh(); }
    assert.equal((await refreshing)[0].status(), 200);
    await review.getByText('REGISTRY-1', { exact: false }).waitFor();

    // Change real grants in the isolated database, then use the same session
    // and visible controls to establish that each authority stays independent.
    const assignment = op.getByTestId('operator-vehicle-assignment');
    try {
      await assignment.getByRole('button', { name: 'تفعيل البوابة', exact: true }).waitFor({ timeout: 10000 });
    } catch (error) {
      console.error('Assignment fixture diagnostics', fleetResponses,
        await assignment.textContent(), await op.getByTestId('operator-vehicle-registry').count());
      throw error;
    }
    await control('revoke-registry');
    stage = 'registry grant revocation';
    const registryDenied = op.waitForResponse(r => new URL(r.url()).pathname === '/operator/fleet/vehicle-registry' && r.request().method() === 'GET');
    const authorityDenied = op.waitForResponse(r => new URL(r.url()).pathname === '/operator/fleet/vehicle-identity-authorities');
    const [deniedRegistryResponse, deniedAuthorityResponse] = await Promise.all([
      registryDenied, authorityDenied, review.getByRole('button', { name: 'تحديث السجل', exact: true }).click(),
    ]);
    assert.equal(deniedRegistryResponse.status(), 403);
    assert.equal(deniedAuthorityResponse.status(), 403);
    await review.getByText('لا تملك صلاحية مراجعة هويات المركبات.', { exact: true }).waitFor();
    assert.equal(await review.getByText('REGISTRY-1', { exact: false }).count(), 0);
    assert.equal(await review.getByRole('button', { name: 'مراجعة الهوية' }).count(), 0);
    const ordinaryRead = op.waitForResponse(r => new URL(r.url()).pathname === '/operator/fleet/vehicles');
    await button(op, 'تحديث الأسطول').click();
    assert.equal((await ordinaryRead).status(), 200);
    const activationRead = op.waitForResponse(r => new URL(r.url()).pathname === '/operator/fleet/vehicle-assignment/activation' && r.request().method() === 'GET');
    await button(assignment, 'تحديث').click();
    assert.equal((await activationRead).status(), 200);
    await button(assignment, 'تفعيل البوابة').waitFor();
    assert.equal(await button(assignment, 'تفعيل البوابة').isEnabled(), true);
    assert.equal(await op.getByText('الحساب غير مخول للوصول إلى لوحة المشغل أو موقوف.', { exact: true }).count(), 0);

    await control('restore-registry');
    stage = 'registry grant restoration';
    const restoredRead = op.waitForResponse(r => new URL(r.url()).pathname === '/operator/fleet/vehicle-registry' && r.request().method() === 'GET');
    const [restoredResponse] = await Promise.all([restoredRead, review.getByRole('button', { name: 'تحديث السجل', exact: true }).click()]);
    assert.equal(restoredResponse.status(), 200);
    await review.getByText('REGISTRY-1', { exact: false }).waitFor();
    await review.getByRole('button', { name: 'مراجعة الهوية' }).waitFor();

    await control('suspend-operator');
    stage = 'Operator suspension';
    const suspendedRead = op.waitForResponse(r => new URL(r.url()).pathname === '/operator/fleet/vehicle-registry' && r.request().method() === 'GET');
    const [suspensionResponse] = await Promise.all([
      suspendedRead,
      review.getByRole('button', { name: 'تحديث السجل', exact: true }).click(),
    ]);
    assert.equal(suspensionResponse.status(), 403);
    await op.getByText('الحساب غير مخول للوصول إلى لوحة المشغل أو موقوف.', { exact: true }).waitFor();
    assert.equal(await op.getByTestId('operator-vehicle-registry').count(), 0);
    assert.equal(await button(op, 'تحديث الأسطول').count(), 0);
    await control('restore-operator');
    await coverage.checkpoint(op);await op.reload();
    await openOperatorSection(op, 'الأسطول والمركبات');
    await review.getByText('REGISTRY-1', { exact: false }).waitFor();
    await button(op, 'تحديث الأسطول').waitFor();
    console.log('PASS registry grant revocation and restoration, independent assignment and Fleet, Operator suspension and recovery');

    // End the real session in another tab while the Fleet page remains open.
    stage = 'expired Operator session';
    const logoutPage = await op.context().newPage();
    await serveFixtureRole(logoutPage, origin, 'operator');
    await coverage.start(logoutPage,'operator',origin);
    await logoutPage.goto(origin);
    const logout = logoutPage.waitForResponse(r => new URL(r.url()).pathname === '/me/logout' && r.request().method() === 'POST');
    const [logoutResponse] = await Promise.all([logout, operatorLogout(logoutPage)]);
    assert.equal(logoutResponse.status(), 204);
    await logoutPage.getByRole('button', { name: 'دخول', exact: true }).waitFor();
    const expiredRead = op.waitForResponse(r => new URL(r.url()).pathname === '/operator/fleet/vehicle-registry' && r.request().method() === 'GET');
    const [expiredResponse] = await Promise.all([expiredRead, review.getByRole('button', { name: 'تحديث السجل', exact: true }).click()]);
    assert.equal(expiredResponse.status(), 401);
    await op.getByRole('button', { name: 'دخول', exact: true }).waitFor();
    assert.equal(await op.getByTestId('operator-vehicle-registry').count(), 0);
    await coverage.finish(logoutPage);await logoutPage.close();
    console.log('PASS expired Operator session clears Fleet and returns to sign-in');

    console.log(JSON.stringify({ vehicleId: receipt.id, reviewRevision: reviewed.revision, accessRecoveryVerified: true }));
    console.log('PASS vehicle registry browser registration, review, preference and lost-response replay');
  } catch (error) {
    if (op) {
      const card = op.getByTestId('operator-vehicle-registry');
      console.error('Operator registry control diagnostics', await card.count(),
        await card.locator('button').evaluateAll(els => els.map(el => ({ text: el.textContent, label: el.getAttribute('aria-label'), loading: el.classList.contains('ant-btn-loading') }))));
      console.error('Operator registry diagnostics', stage, fleetResponses.slice(-18),
        (await op.locator('body').innerText()).slice(-1200));
    }
    throw error;
  } finally { try{await coverage.finishAll();}finally{await browser.close();}; }
}
verify().catch(error => { console.error('Vehicle registry browser:', error.message); process.exitCode = 1; });
