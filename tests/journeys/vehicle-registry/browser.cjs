const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openOperatorSection } = require('../_shared/operator-navigation.cjs');

async function verify() {
  const [origin, captain, operator] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  const open = async (role, credentials) => {
    const page = await browser.newPage({ viewport: role === 'captain' ? { width: 390, height: 850 } : { width: 1280, height: 850 } });
    await serveFixtureRole(page, origin, role);
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(credentials[0]);
    await page.getByLabel('كلمة المرور', { exact: true }).fill(credentials[1]);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    return page;
  };
  const button = (page, name) => page.getByRole('button', { name, exact: true });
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
    await cap.reload();
    await registry.getByText('توجد محاولة لم تتأكد نتيجتها.').waitFor();
    const replay = cap.waitForResponse(r => new URL(r.url()).pathname === '/captain/vehicle-registry' && r.request().method() === 'POST');
    await registry.getByRole('button', { name: 'إعادة إرسال الطلب نفسه' }).click();
    const replayResponse = await replay;
    assert.equal(replayResponse.status(), 200);
    assert.deepEqual(await replayResponse.json(), receipt);
    assert.deepEqual(attempts[0], attempts[1]);
    await registry.getByText('REGISTRY-1', { exact: false }).waitFor();

    const op = await open('operator', operator);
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
    await op.reload();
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
    console.log(JSON.stringify({ vehicleId: receipt.id, reviewRevision: reviewed.revision }));
    console.log('PASS vehicle registry browser registration, review, preference and lost-response replay');
  } finally { await browser.close(); }
}
verify().catch(error => { console.error('Vehicle registry browser:', error.message); process.exitCode = 1; });
