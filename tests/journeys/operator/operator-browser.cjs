const {verifyBrandFont}=require('../_shared/verify-brand-font.cjs');
const { BrowserCoverage } = require('../_shared/browser-coverage.cjs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { readFileSync } = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

async function verify() {
 const [url, operatorCreds, nonOperatorCreds, customerPersonId, returnStoreName, publishStoreName, candidatePersonId, pubStoreId] = JSON.parse(readFileSync(0, 'utf8'));
 assert.match(url, /^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const root = path.resolve(process.env.BTHWANI_WORKTREE, 'apps', 'operator', 'dist');
 const coverage = new BrowserCoverage();
 const browser = await launchBrowser();
 const {themes}=await import('../../../packages/design-tokens/src/index.ts');
 const rgb=hex=>'rgb('+hex.slice(1).match(/../g).map(x=>parseInt(x,16)).join(', ')+')';
 try {
  async function openOperatorApp([email, password]) {
   const page = await browser.newPage({ viewport: { width: 1280, height: 800 } });
   await page.route(url + '/**', (route) => {
    const pathname = new URL(route.request().url()).pathname;
    if (pathname === '/') return route.fulfill({ path: path.join(root, 'index.html') });
    if (pathname.startsWith('/assets/')) {
     const file = path.resolve(root, '.' + pathname);
     assert.ok(file.startsWith(root + path.sep));
     return route.fulfill({ path: file });
    }
    return route.continue();
   });
   await coverage.start(page, 'operator', url);
   await page.goto(url);
   assert.equal(await page.evaluate(() => document.documentElement.dir), 'rtl');
   await verifyBrandFont(page,"operator");
   const signIn=page.getByRole('button',{name:'دخول',exact:true});
   await signIn.waitFor();
   for(const mode of ['dark','light']){
    await page.emulateMedia({colorScheme:mode,reducedMotion:'reduce'});
    await page.waitForFunction(({fill,text,mode})=>{
     const button=[...document.querySelectorAll('button')].find(e=>e.textContent.trim()==='دخول');
     return document.documentElement.style.colorScheme===mode&&button&&getComputedStyle(button).backgroundColor===fill&&getComputedStyle(button).color===text;
    },{fill:rgb(themes[mode].action),text:rgb(themes[mode].onAction),mode});
   }
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByRole('button', { name: 'دخول' }).click();
   return page;
  }

  if (process.argv[2] === '--order-terms') {
   const [legacyId, zeroId] = [nonOperatorCreds, customerPersonId];
   const page = await openOperatorApp(operatorCreds);
   await page.getByRole('tab', { name: 'دفتر الأستاذ' }).click();
   const queue = page.getByRole('region', { name: 'طلبات مكتملة بانتظار التسوية', exact: true });
   const rowFor = id => queue.locator('tbody tr').filter({
    has: page.locator('td:first-child').filter({ hasText: new RegExp('^' + id + '$') }),
   });
   const unknown = rowFor(legacyId);
   const zero = rowFor(zeroId);
   await unknown.getByText('تحتاج مطابقة الشروط', { exact: true }).waitFor();
   assert.ok(await unknown.getByRole('button', { name: 'تسوية الطلب' }).isDisabled());
   await zero.waitFor();
   assert.equal((await zero.locator('td').nth(4).innerText()).trim(), '0');
   assert.ok(await zero.getByRole('button', { name: 'تسوية الطلب' }).isEnabled());
   const requests = [];
   page.on('request', request => {
    if (request.method() === 'POST' && new URL(request.url()).pathname.endsWith('/settle')) requests.push(new URL(request.url()).pathname);
   });
   await zero.getByRole('button', { name: 'تسوية الطلب' }).click();
   await zero.waitFor({ state: 'detached' });
   await unknown.getByText('تحتاج مطابقة الشروط', { exact: true }).waitFor();
   assert.ok(await unknown.getByRole('button', { name: 'تسوية الطلب' }).isDisabled());
   assert.deepEqual(requests, ['/operator/orders/' + zeroId + '/settle']);
   console.log('PASS actual Operator renders unknown terms and settles known zero without mutation of unknown order');
   return;
  }

  const deniedPage = await openOperatorApp(nonOperatorCreds);
  await deniedPage.getByText('الحساب غير مخول للوصول إلى لوحة المشغل أو موقوف.', { exact: true }).waitFor();
  await deniedPage.getByRole('button', { name: 'تسجيل الخروج' }).click();
  await deniedPage.getByRole('button', { name: 'دخول' }).waitFor();
  await coverage.finish(deniedPage);
  await deniedPage.close();

  const page = await openOperatorApp(operatorCreds);
  const returnRow = page.locator('tr', { hasText: returnStoreName });
  const publishRow = page.locator('tr', { hasText: publishStoreName });
  await returnRow.waitFor();
  await publishRow.waitFor();

  await returnRow.getByRole('button', { name: 'إعادة للمسودة' }).click();
  await page.getByRole('button', { name: 'تأكيد الإعادة' }).click();
  await page.getByText('ملاحظة المراجعة مطلوبة عند الإعادة للمسودة.', { exact: true }).waitFor();
  await page.getByLabel('ملاحظة المراجعة').fill('يرجى توضيح العنوان');
  await page.getByRole('button', { name: 'تأكيد الإعادة' }).click();
  await returnRow.waitFor({ state: 'detached' });

  await publishRow.getByRole('button', { name: 'اعتماد ونشر' }).click();
  await publishRow.waitFor({ state: 'detached' });

  await page.getByRole('tab', { name: 'شحن المحافظ' }).click();
  await page.getByLabel('رقم الشخص').fill(String(customerPersonId));
  await page.getByLabel('المبلغ بالوحدة الصغرى').fill('250');
  await page.getByLabel('العملة').fill('YER');

  let intent;
  await page.route(url + '/operator/wallets/credit', async (route) => {
   if (route.request().method() !== 'POST') return route.continue();
   const body = route.request().postDataJSON();
   if (intent) {
    assert.deepEqual(body, intent);
    return route.continue();
   }
   intent = body;
   const response = await route.fetch();
   assert.equal(response.status(), 200);
   await route.abort();
  });

  // No request may leave the form for a fractional or unsafe amount.
  for (const invalid of ['250.5', '9007199254740992', '1e3']) {
   await page.getByLabel('المبلغ بالوحدة الصغرى').fill(invalid);
   await page.getByRole('button', { name: 'شحن المحفظة' }).click();
   await page.getByText('أدخل رقم شخص ومبلغًا صحيحين ورمز عملة من 3 أحرف.', { exact: true }).waitFor();
   assert.equal(intent, undefined);
  }
  await page.getByLabel('المبلغ بالوحدة الصغرى').fill('٢٥٠');
  await page.getByRole('button', { name: 'شحن المحفظة' }).click();
  await page.getByText('تعذر الوصول للخدمة، يمكنك إعادة المحاولة بأمان بنفس الطلب.', { exact: true }).waitFor();
  assert.equal(intent.amountMinor, 250);
  await page.getByRole('button', { name: 'شحن المحفظة' }).click();
  await page.getByText(/تم شحن المحفظة بنجاح/).waitFor();

  const admissionWrites = [];
  page.on('request', request => {
   const pathname = new URL(request.url()).pathname;
   if (request.method() === 'PUT' && /^\/operator\/(merchants|captains)\/[^/]+$/.test(pathname)) admissionWrites.push(pathname);
  });
  async function exactAdmission(kind, buttonName) {
   const input = page.locator('#'+kind+'-person-id');
   const save = page.getByRole('button', {name:buttonName});
   const before = [...admissionWrites];
   for (const invalid of [String(candidatePersonId)+'.1','0','1e3','9007199254740992','']) {
    await input.fill(invalid);
    await save.click();
    await page.getByText('أدخل رقم شخص صحيحًا.',{exact:true}).waitFor();
    assert.equal(await input.inputValue(),invalid);
    assert.deepEqual(admissionWrites,before);
   }
   const target='/operator/'+(kind==='merchant'?'merchants':'captains')+'/'+candidatePersonId;
   await input.fill(String(candidatePersonId).replace(/[0-9]/g,digit=>String.fromCharCode(0x660+Number(digit))));
   const response=page.waitForResponse(r=>r.url()===url+target&&r.request().method()==='PUT');
   await save.click();
   assert.equal((await response).status(),200);
   assert.deepEqual(admissionWrites,[...before,target]);
  }
  await page.getByRole('tab', { name: 'إدارة التجار' }).click();
  await exactAdmission('merchant','حفظ حالة التاجر');
  await page.getByText(`تم تحديث التاجر للشخص رقم ${candidatePersonId} إلى نشط.`, { exact: true }).waitFor();
  const merchantRow = page.locator('tr').filter({ has: page.getByRole('cell', { name: String(candidatePersonId), exact: true }) });
  await merchantRow.getByRole('button', { name: 'إيقاف' }).click();
  await page.getByText(`تم تحديث التاجر للشخص رقم ${candidatePersonId} إلى موقوف.`, { exact: true }).waitFor();
  await merchantRow.getByRole('button', { name: 'تفعيل' }).click();
  await page.getByText(`تم تحديث التاجر للشخص رقم ${candidatePersonId} إلى نشط.`, { exact: true }).waitFor();

  await page.getByRole('tab', { name: 'إدارة الكباتن' }).click();
  await exactAdmission('captain','حفظ حالة الكابتن');
  await page.getByText(`تم تحديث حالة الكابتن للشخص رقم ${candidatePersonId} إلى نشط.`, { exact: true }).waitFor();
  const captainRow = page.locator('tr').filter({ has: page.getByRole('cell', { name: String(candidatePersonId), exact: true }) });
  await captainRow.getByRole('button', { name: 'إيقاف' }).click();
  await page.getByText(`تم تحديث حالة الكابتن للشخص رقم ${candidatePersonId} إلى موقوف.`, { exact: true }).waitFor();
  await captainRow.getByRole('button', { name: 'تفعيل' }).click();
  await page.getByText(`تم تحديث حالة الكابتن للشخص رقم ${candidatePersonId} إلى نشط.`, { exact: true }).waitFor();

  await page.getByRole('tab', { name: 'دفتر الأستاذ' }).click();
  await page.getByText('حسابات دفتر الأستاذ', { exact: true }).waitFor();
  await page.getByText('شحن محفظة', { exact: true }).first().waitFor();
  await page.getByText('إعدادات العمولة التجريبية للمتاجر', { exact: true }).waitFor();
  await page.getByText('طلبات مكتملة بانتظار التسوية', { exact: true }).waitFor();
  const commissionWrites = [];
  page.on('request', request => {
   if (request.method() === 'PUT' && /\/operator\/stores\/[^/]+\/commission$/.test(new URL(request.url()).pathname)) {
    commissionWrites.push({ path: new URL(request.url()).pathname, body: request.postDataJSON() });
   }
  });
  const commissionStore = page.locator('#commission-store-id');
  const commissionRate = page.locator('#commission-bps');
  const saveCommission = page.getByRole('button', { name: 'حفظ العمولة' });
  const invalidCommission = page.getByText('أدخل رقم متجر صحيحًا ونسبة عمولة بين 0 و5000 نقطة أساس.', { exact: true });
  for (const [store, rate] of [[String(pubStoreId),'500.5'],[String(pubStoreId),'5001'],[String(pubStoreId),'1e3'],[String(pubStoreId),''],[String(pubStoreId)+'.1','500'],['9007199254740992','500'],['0','500']]) {
   await commissionStore.fill(store);
   await commissionRate.fill(rate);
   await saveCommission.click();
   await invalidCommission.waitFor();
   assert.equal(await commissionStore.inputValue(),store);
   assert.equal(await commissionRate.inputValue(),rate);
   assert.deepEqual(commissionWrites,[]);
  }
  await commissionStore.fill(String(pubStoreId));
  for (const [input,rate] of [['٠',0],['٥٠٠',500]]) {
   await commissionRate.fill(input);
   const saved = page.waitForResponse(response => response.url() === url+'/operator/stores/'+pubStoreId+'/commission' && response.request().method() === 'PUT');
   await saveCommission.click();
   assert.equal((await saved).status(),200);
   await page.getByText(`تم حفظ عمولة المتجر رقم ${pubStoreId} (${rate} نقطة أساس).`, { exact: true }).waitFor();
  }
  assert.deepEqual(commissionWrites,[0,500].map(commissionBps=>({path:'/operator/stores/'+pubStoreId+'/commission',body:{commissionBps}})));
  console.log('PASS Operator rejects nonexact commission inputs and preserves explicit zero and Arabic digits');

  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
  await page.getByRole('button', { name: 'تسجيل الخروج' }).click();
  await page.getByRole('button', { name: 'دخول' }).waitFor();
 } finally {
  try { await coverage.finishAll(); } finally { await browser.close(); }
 }
}

verify().catch((error) => {
 console.error('Operator browser check failed', error.stack || error);
 process.exitCode = 1;
});
