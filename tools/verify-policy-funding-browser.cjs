// Read-only verification against the local synthetic profile.
const assert = require('node:assert/strict');
const {chromium, login, audit} = require('./browser-synthetic-session.cjs');

(async () => {
  const browser = await chromium.launch({channel:'chrome', args:['--no-sandbox','--no-proxy-server']});
  try {
    const {page, origin} = await login(browser, 'operator');
    await page.goto(origin + '/#/policies', {waitUntil:'domcontentloaded'});
    const link = page.getByRole('link', {name:'فتح إدارة ميزانية اشتراكات التوصيل'});
    await link.waitFor({timeout:60000});
    const card = page.locator('.ant-card').filter({has:link}).first();
    assert.ok((await card.innerText()).includes('الإصدار'));
    assert.equal(await card.getByRole('button').count(), 0);
    await audit(page, card);
    const endpoint = '**/operator/finance/synthetic-delivery-funding';
    await page.route(endpoint, route => route.fulfill({status:403, contentType:'application/json', body:'{}'}));
    await page.getByRole('button', {name:'تحديث السياسات'}).click();
    const denied = page.locator('.ant-card').filter({hasText:'ميزانية اشتراكات التوصيل التجريبية'}).first();
    await denied.getByText('لا تتوفر صلاحية عرض هذه القاعدة.').waitFor({timeout:30000});
    assert.equal(await denied.getByRole('link').count(), 0);
    assert.equal(await denied.getByText(/الإصدار/).count(), 0);
    await page.unroute(endpoint);
    await page.getByRole('button', {name:'تحديث السياسات'}).click();
    await link.click({timeout:60000});
    assert.ok(page.url().includes('/ledger?view=synthetic-delivery-funding'));
    await page.getByTestId('synthetic-delivery-funding').waitFor({timeout:60000});
    await page.reload({waitUntil:'domcontentloaded'});
    await page.getByTestId('synthetic-delivery-funding').waitFor({timeout:60000});
    await page.goto(origin + '/#/policies', {waitUntil:'domcontentloaded'});
    const plansLink = page.getByRole('link', {name:'فتح إدارة اشتراكات التوصيل'});
    await plansLink.waitFor({timeout:60000});
    const plans = page.locator('.ant-card').filter({has:plansLink}).first();
    assert.ok((await plans.innerText()).includes('الإصدار'));
    assert.equal(await plans.getByRole('button').count(), 0);
    await audit(page, plans);
    await page.route('**/development/delivery-study/operator', route =>
      route.fulfill({status:403, contentType:'application/json', body:'{}'}));
    await page.getByRole('button', {name:'تحديث السياسات'}).click();
    const deniedPlans = page.locator('.ant-card').filter({hasText:'خطط اشتراكات التوصيل التجريبية'}).first();
    await deniedPlans.getByText('لا تتوفر صلاحية عرض هذه القاعدة.').waitFor({timeout:30000});
    assert.equal(await deniedPlans.getByRole('link').count(), 0);
    assert.equal(await deniedPlans.getByText(/الإصدار/).count(), 0);
    await page.unroute('**/development/delivery-study/operator');
    await page.getByRole('button', {name:'تحديث السياسات'}).click();
    await plansLink.click({timeout:60000});
    assert.ok(page.url().includes('/delivery-subscriptions'));
    console.log('PASS synthetic funding and plan references, denied readback, owner navigation, reload and Arabic RTL/axe');
  } finally {
    await browser.close();
  }
})().catch(error => {console.error(error); process.exitCode=1;});
