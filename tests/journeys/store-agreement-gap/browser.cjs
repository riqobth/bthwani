const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const net = require('node:net');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
const { BrowserCoverage } = require('../_shared/browser-coverage.cjs');

async function verify() {
  const [origin, customer, merchant, otherCustomer, storeId, itemId, freeId, areaId, socketPath, future, current] = JSON.parse(readFileSync(0, 'utf8'));
  assert.match(origin, /^http:\/\/127\.0\.0\.1:[0-9]+$/);
  const control = command => new Promise((resolve, reject) => {
    assert.ok(['activate-future', 'activate-current', 'revoke-merchant', 'restore-merchant'].includes(command));
    const socket = net.createConnection({ path: socketPath });
    let reply = '';
    socket.setTimeout(120000, () => socket.destroy(new Error('Fixture control timed out')));
    socket.on('connect', () => socket.end(command + '\n'));
    socket.on('data', data => { reply += data.toString('ascii'); });
    socket.on('error', reject);
    socket.on('end', () => reply === 'ok\n' ? resolve() : reject(new Error('Fixture control rejected ' + command)));
  });
  const browser = await launchBrowser();
  const coverage = new BrowserCoverage();
  const pages = [];
  let stage = 'login';
  const button = (page, name) => page.getByRole('button', { name, exact: true });
  const readiness = response => new URL(response.url()).pathname === `/public/stores/${storeId}/checkout-payment-readiness` &&
    response.request().method() === 'GET';
  const ownerRead = response => new URL(response.url()).pathname === `/stores/${storeId}/agreement-readiness` &&
    response.request().method() === 'GET';
  const orderPost = response => new URL(response.url()).pathname === '/orders' && response.request().method() === 'POST';
  const login = async (role, credentials) => {
    const page = await browser.newPage({ viewport: role === 'customer' ? { width: 390, height: 844 } : { width: 1200, height: 850 } });
    pages.push(page);
    await serveFixtureRole(page, origin, role);
    await coverage.start(page, role, origin);
    await page.goto(origin + (role === 'customer' ? '/?account=1' : '/'));
    await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(credentials[0]);
    await page.getByLabel('كلمة المرور', { exact: true }).fill(credentials[1]);
    await button(page, 'دخول').click();
    await button(page, role === 'customer' ? 'تسجيل الخروج' : 'نظرة عامة').waitFor();
    return page;
  };
  const add = async (page, id, expected = 'wallet') => {
    await coverage.checkpoint(page);
    await page.goto(origin + '/store/' + storeId);
    const ready = page.waitForResponse(readiness);
    await page.getByTestId('market-offer-' + id).getByRole('button', { name: /^إضافة / }).click();
    const response = await ready;
    if (expected === 'unavailable') assert.equal(response.status(), 503);
    else assert.equal((await response.json()).state, expected);
    await page.getByTestId('cart-line-' + id).waitFor();
  };
  const destination = async (page, blocked = false) => {
    await button(page, 'كابتن بثواني').click();
    await page.getByLabel('اسم المستلم', { exact: true }).fill('مستلم الاتفاقية');
    await page.getByLabel('عنوان التوصيل', { exact: true }).fill('شارع الاتفاقية');
    await button(page, 'تأكيد الطلب').waitFor();
    assert.equal(await button(page, 'تأكيد الطلب').isDisabled(), blocked);
  };
  const checkDestination = async page => {
    assert.equal(await page.getByLabel('اسم المستلم', { exact: true }).inputValue(), 'مستلم الاتفاقية');
    assert.equal(await page.getByLabel('عنوان التوصيل', { exact: true }).inputValue(), 'شارع الاتفاقية');
  };
  const recheckCustomer = async (page, state) => {
    const read = page.waitForResponse(readiness);
    await button(page, 'إعادة التحقق').click();
    assert.equal((await (await read).json()).state, state);
  };
  const recheckMerchant = async (page, status) => {
    const read = page.waitForResponse(ownerRead);
    await button(page, 'إعادة التحقق من الاتفاقيات').click();
    assert.equal((await read).status(), status);
  };
  try {
    const checkout = await login('customer', customer);
    stage = 'prepare checkout and independent open cart';
    await add(checkout, itemId);
    await destination(checkout);
    const openCart = await login('customer', otherCustomer);
    const unavailable = page => page.route(url => url.pathname === `/public/stores/${storeId}/checkout-payment-readiness`,
      route => route.fulfill({ status: 503, json: { error: 'unavailable' } }), { times: 1 });
    await unavailable(openCart);
    await add(openCart, itemId, 'unavailable');
    await openCart.getByText('تعذّر التحقق من طريقة الدفع. احتفظنا بسلتك وعنوانك.', { exact: true }).waitFor();
    await destination(openCart, true);
    const free = await login('customer', otherCustomer);
    await unavailable(free);
    await add(free, freeId, 'unavailable');
    await free.getByText('تعذّر التحقق من طريقة الدفع. احتفظنا بسلتك وعنوانك.', { exact: true }).waitFor();
    const owner = await login('merchant', merchant);
    await button(owner, 'نظرة عامة').waitFor();

    stage = 'gap opens after successful read and before commit';
    let opened = false;
    await checkout.route(url => url.pathname === '/orders', async route => {
      if (route.request().method() !== 'POST' || opened) return route.continue();
      opened = true;
      const body = route.request().postDataJSON();
      assert.equal(body.deliveryDestination.serviceAreaId, areaId);
      await control('activate-future');
      return route.continue();
    });
    const denied = checkout.waitForResponse(orderPost, { timeout: 120000 });
    await button(checkout, 'تأكيد الطلب').click();
    assert.equal((await denied).status(), 409);
    assert.ok(opened);
    await checkout.getByText('محاولة شراء محفوظة', { exact: true }).waitFor();
    await checkout.getByText('توصيل: مستلم الاتفاقية · شارع الاتفاقية', { exact: true }).waitFor();

    stage = 'open cart and free pickup revalidate during gap';
    // The Store's periodic refresh can already have rechecked this cart.
    // The retry is available for both a failed read and a known gap.
    assert.ok(await button(openCart, 'تأكيد الطلب').isDisabled());
    await checkDestination(openCart);
    await recheckCustomer(openCart, 'agreement_gap');
    await openCart.getByTestId('checkout-agreement-gap').waitFor();
    await openCart.getByTestId('cart-line-' + itemId).waitFor();
    await checkDestination(openCart);
    assert.ok(await button(openCart, 'تأكيد الطلب').isDisabled());
    // A zero-total cart is still subject to the same agreement decision.
    await recheckCustomer(free, 'agreement_gap');
    await free.getByTestId('checkout-agreement-gap').waitFor();
    await free.getByTestId('cart-line-' + freeId).waitFor();
    assert.ok(await button(free, 'تأكيد الطلب').isDisabled());

    stage = 'Merchant scoped blocker and handoff';
    await coverage.checkpoint(owner);
    await owner.reload();
    await owner.getByText(/الدفع غير متاح حاليًا لهذا المتجر بالعملات YER/).waitFor();
    await button(owner, 'مراجعة اتفاقيات المتجر').click();
    await owner.getByText(current, { exact: true }).waitFor();
    await owner.getByText(future, { exact: true }).waitFor();
    await owner.getByText(/تمت المراجعة · مجدولة للسريان/).first().waitFor();
    assert.equal(await owner.getByRole('button', { name: /تفعيل/ }).count(), 0, 'Merchant cannot activate terms');

    stage = 'revoked Merchant access clears agreement evidence and restores';
    await control('revoke-merchant');
    await recheckMerchant(owner, 404);
    await owner.getByText('تعذر التحقق من جاهزية اتفاقيات هذا المتجر. أعد المحاولة.', { exact: true }).waitFor();
    assert.equal(await owner.getByText(current, { exact: true }).count(), 0);
    assert.equal(await owner.getByText(future, { exact: true }).count(), 0);
    await control('restore-merchant');
    await recheckMerchant(owner, 200);
    await owner.getByText(/الدفع غير متاح حاليًا لهذا المتجر بالعملات YER/).waitFor();
    await button(owner, 'عرض الاتفاقيات').click();
    await owner.getByText(current, { exact: true }).waitFor();
    await owner.getByText(future, { exact: true }).waitFor();

    stage = 'effective agreement restores cart and Merchant readiness';
    await control('activate-current');
    await recheckMerchant(owner, 200);
    await owner.getByText(/الدفع غير متاح حاليًا لهذا المتجر بالعملات YER/).waitFor({ state: 'detached' });
    await recheckCustomer(openCart, 'wallet');
    await openCart.getByTestId('checkout-agreement-gap').waitFor({ state: 'detached' });
    await openCart.getByTestId('cart-line-' + itemId).waitFor();
    await checkDestination(openCart);
    assert.ok(await button(openCart, 'تأكيد الطلب').isEnabled());
    await recheckCustomer(free, 'wallet');
    await free.getByTestId('cart-line-' + freeId).waitFor();
    assert.ok(await button(free, 'تأكيد الطلب').isEnabled());

    stage = 'retry saved checkout using retained destination';
    const resumed = checkout.waitForResponse(orderPost);
    await button(checkout, 'متابعة الحجز السابق').click();
    const response = await resumed;
    assert.equal(response.status(), 200);
    const request = response.request().postDataJSON();
    assert.equal(request.deliveryDestination.serviceAreaId, areaId);
    assert.equal(request.deliveryDestination.recipientName, 'مستلم الاتفاقية');
    assert.equal(request.deliveryDestination.address, 'شارع الاتفاقية');
    const order = await response.json();
    await button(checkout, 'عرض إيصال الطلب رقم ' + order.id).waitFor();
    for (const page of pages) await coverage.checkpoint(page);
    console.log(JSON.stringify({ recoveryVerified: true, orderId: order.id }));
  } catch (error) {
    console.error('Agreement gap stage:', stage);
    throw error;
  } finally {
    try { await coverage.finishAll(); } finally { await browser.close(); }
  }
}
verify().catch(error => { console.error(error.message); process.exitCode = 1; });
