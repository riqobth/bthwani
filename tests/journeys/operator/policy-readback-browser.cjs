const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { openOperatorSection } = require('../_shared/operator-navigation.cjs');

const isRead = (path, response) =>
  new URL(response.url()).pathname === path && response.request().method() === 'GET' && response.status() === 200;
const policyPath = '/operator/commission-policies';
const policyWrite = request => request.method() === 'PUT' && /\/operator\/stores\/\d+\/commission-policy$/.test(new URL(request.url()).pathname);

async function selectStore(page, store, name = 'Policy Store') {
  const label = `${name} · #${store}`;
  if (await page.locator('.ant-select-content').filter({hasText:label}).isVisible()) return;
  await page.getByLabel('متجر العمولة').click();
  await page.locator('.ant-select-dropdown').getByText(label, {exact:true}).click();
  await page.locator('#commission-bps').waitFor();
}

async function publish(page, store, bps, name = 'Policy Store') {
  await selectStore(page, store, name);
  assert.equal(await page.locator('#commission-bps').inputValue(), '');
  await page.locator('#commission-bps').fill(String(bps));
  await page.getByRole('button', {name:'حفظ العمولة', exact:true}).click();
  const response = page.waitForResponse(r => policyWrite(r.request()));
  await page.getByRole('button', {name:'تأكيد النشر', exact:true}).click();
  assert.equal((await response).status(), 200);
  await page.getByText('تم تأكيد طلب العمولة. يجري تحميل السياسة الحالية.', {exact:true}).waitFor();
  await page.getByText(`العمولة الحالية · ${(bps/100).toFixed(2)}%`, {exact:true}).waitFor();
}

(async () => {
  const [origin, [email, password], store, second, initialAllowed] = JSON.parse(readFileSync(0, 'utf8'));
  const browser = await launchBrowser();
  const coverage=new BrowserCoverage();
  try {
    const page = await browser.newPage({viewport:{width:1280,height:800}});
    page.setDefaultTimeout(15000);
    await serveFixtureRole(page, origin, 'operator');
    await coverage.start(page,'operator',origin);
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByRole('button', {name:'دخول', exact:true}).click();
    await openOperatorSection(page, 'السياسات');
    await selectStore(page, store);
    await page.getByText('العمولة الحالية · 1.00%', {exact:true}).waitFor();
    await publish(page, store, 250);

    // A committed request can lose its response. Reload and replay the exact
    // command before allowing another publication.
    const commands = [];
    const capture = request => { if (policyWrite(request)) commands.push(request.postDataJSON()); };
    page.on('request', capture);
    await page.route(url => /\/operator\/stores\/\d+\/commission-policy$/.test(url.pathname), async route => {
      assert.equal((await route.fetch()).status(), 200);
      await route.abort();
    }, {times:1});
    await page.locator('#commission-bps').fill('300');
    await page.getByRole('button', {name:'حفظ العمولة', exact:true}).click();
    await page.getByRole('button', {name:'تأكيد النشر', exact:true}).click();
    await page.getByText('تعذّر تأكيد النتيجة. أعد التحقق باستخدام الطلب نفسه قبل أي تعديل جديد.', {exact:true}).waitFor();
    await coverage.checkpoint(page);await page.reload();
    await openOperatorSection(page, 'السياسات');
    const retry = page.getByRole('button', {name:'التحقق من الطلب نفسه', exact:true});
    await retry.waitFor();
    const replay = page.waitForResponse(r => policyWrite(r.request()));
    await retry.click();
    assert.equal((await replay).status(), 200);
    await page.getByText('تم تأكيد طلب العمولة. يجري تحميل السياسة الحالية.', {exact:true}).waitFor();
    assert.equal(commands.length, 2);
    assert.deepEqual(commands[0], commands[1]);
    page.off('request', capture);
    await selectStore(page, store);
    await page.getByText('العمولة الحالية · 3.00%', {exact:true}).waitFor();

    // A lost response followed by revoked authority must not block other Stores.
    // The permission hint is simulated here. SQL tests exercise actual revocation.
    const restricted = async route => {
      const response = await route.fetch();
      const policies = await response.json();
      await route.fulfill({response, json:policies.map(p => p.storeId === store ? {...p, canManage:false} : p)});
    };
    const policyRead = url => url.pathname === policyPath;
    await page.route(policyRead, restricted);
    let original;
    await page.route(url => /\/operator\/stores\/\d+\/commission-policy$/.test(url.pathname), async route => {
      original = route.request().postDataJSON();
      assert.equal((await route.fetch()).status(), 200);
      await route.abort();
    }, {times:1});
    await page.locator('#commission-bps').fill('400');
    await page.getByRole('button', {name:'حفظ العمولة', exact:true}).click();
    await page.getByRole('button', {name:'تأكيد النشر', exact:true}).click();
    const unresolved = page.getByText(`نتيجة طلب العمولة للمتجر #${store} غير محسومة`, {exact:true});
    await unresolved.waitFor();
    assert.ok((await unresolved.boundingBox()).width > 120, 'Recovery text must remain readable in the policy card');
    assert.equal(await page.getByRole('button', {name:'التحقق من الطلب نفسه', exact:true}).isDisabled(), true);
    await page.getByRole('button', {name:'أرشفة الطلب غير المحسوم', exact:true}).click();
    await page.getByRole('button', {name:'أرشفة الطلب', exact:true}).click();
    await page.getByText(`طلب مؤرشف غير محسوم · المتجر #${store}`, {exact:true}).waitFor();
    await selectStore(page, second, 'Policy Second');
    await publish(page, second, 150, 'Policy Second');
    await page.unroute(policyRead, restricted);
    await page.getByRole('button', {name:'استعادة الطلب للتحقق', exact:true}).click();
    const restored = page.waitForRequest(policyWrite);
    await page.getByRole('button', {name:'التحقق من الطلب نفسه', exact:true}).click();
    assert.deepEqual((await restored).postDataJSON(), original);
    await page.getByText('تم تأكيد طلب العمولة. يجري تحميل السياسة الحالية.', {exact:true}).waitFor();
    await selectStore(page, store);
    await page.getByText('العمولة الحالية · 4.00%', {exact:true}).waitFor();

    const appearanceRead = page.waitForResponse(r => isRead('/operator/appearance/apps/merchant', r));
    await page.getByRole('button', {name:'إدارة تخصيص التاجر', exact:true}).click();
    await appearanceRead;
    const permission = page.getByRole('switch', {name:'السماح للتاجر بتخصيص تطبيقه'});
    await permission.waitFor();
    assert.equal(await permission.getAttribute('aria-checked'), String(initialAllowed));
    await permission.click();
    await page.getByRole('button', {name:'حفظ المسودة', exact:true}).click();
    await page.getByText('حُفظت المسودة.', {exact:true}).waitFor();
    await page.getByRole('button', {name:'نشر المسودة', exact:true}).click();
    await page.getByText('تأكيد نشر سياسة تخصيص التاجر',{exact:true}).waitFor();
    await page.getByRole('button',{name:'إلغاء',exact:true}).click();
    await page.getByRole('button',{name:'نشر المسودة',exact:true}).click();
    await page.getByRole('button',{name:'تأكيد النشر',exact:true}).click();
    await page.getByText('نُشر المظهر.', {exact:true}).waitFor();
    await page.getByRole('button',{name:'إعادة التحميل',exact:true}).click();
    await page.getByText('الإصدار السابق',{exact:true}).waitFor();
    const restores=[];
    const observeRestore=request=>{
      if(request.method()==='POST'&&request.postDataJSON()?.command==='restore')restores.push(request.url());
    };
    page.on('request',observeRestore);
    await page.locator('#app-appearance-restore').click();
    await page.locator('#app-appearance-restore').press('ArrowDown');
    await page.locator('#app-appearance-restore').press('Enter');
    await page.getByRole('button',{name:'استرجاع الإصدار',exact:true}).click();
    await page.getByText('تأكيد استرجاع مظهر التاجر',{exact:true}).waitFor();
    await page.getByRole('button',{name:'إلغاء',exact:true}).click();
    assert.deepEqual(restores,[]);
    page.off('request',observeRestore);
    await openOperatorSection(page, 'السياسات');
    await selectStore(page, store);
    await page.getByText(initialAllowed ? 'التخصيص موقوف' : 'التخصيص مسموح', {exact:true}).waitFor();

    // A delayed old read cannot replace a later read after navigation.
    let release, captured;
    const gate = new Promise(resolve => { release = resolve; });
    const received = new Promise(resolve => { captured = resolve; });
    await page.route(url => url.pathname === policyPath, async route => {
      const response = await route.fetch(); captured();
      await gate;
      await route.fulfill({response});
    }, {times:1});
    try {
      await page.getByRole('button', {name:'تحديث السياسات', exact:true}).click();
      await received;
      await openOperatorSection(page, 'دفتر الأستاذ');
      await openOperatorSection(page, 'السياسات');
      await selectStore(page, store);
      await page.getByText('العمولة الحالية · 4.00%', {exact:true}).waitFor();
      const oldRead = page.waitForResponse(r => isRead(policyPath, r));
      release();
      await (await oldRead).finished();
      await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
      await page.getByText('العمولة الحالية · 4.00%', {exact:true}).waitFor();
    } finally { release(); }

    await page.route(url => url.pathname === policyPath,
      route => route.fulfill({status:503, json:{code:'unavailable'}}), {times:1});
    await page.getByRole('button', {name:'تحديث السياسات', exact:true}).click();
    await page.getByText('تعذّر تحميل سياسة العمولة أو الطلبات المحفوظة. أعد التحقق قبل المتابعة.', {exact:true}).waitFor();
    assert.equal(await page.getByText('العمولة الحالية · 4.00%', {exact:true}).count(), 0);
    await page.getByText(initialAllowed ? 'التخصيص موقوف' : 'التخصيص مسموح', {exact:true}).waitFor();
    await page.getByRole('button', {name:'إعادة التحقق', exact:true}).click();
    await page.getByText('العمولة الحالية · 4.00%', {exact:true}).waitFor();
    console.log('PASS policy publication, lost response replay, revoked Store isolation, archive and delayed reads');
  } finally { try{await coverage.finishAll();}finally{await browser.close();}; }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
