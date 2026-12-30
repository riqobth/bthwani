// Local synthetic Policy Center and Finance editor. No writes.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {page,origin}=await login(browser,'operator');
  await page.goto(origin+'/#/policies',{waitUntil:'domcontentloaded'});
  const card=page.locator('.ant-card').filter({hasText:'اتفاقيات تمويل حدود التوصيل'}).first();
  const store=card.getByRole('combobox',{name:'متجر اتفاقية التمويل'});
  const currency=card.getByRole('textbox',{name:'عملة اتفاقية التمويل'});
  const link=card.getByRole('link',{name:'فتح اتفاقيات تمويل التوصيل لهذا المتجر'});
  await store.click({timeout:60000});
  await page.locator('.ant-select-dropdown:visible .ant-select-item-option').first().click();
  await link.waitFor({timeout:30000});
  const href=await link.getAttribute('href');
  assert.ok(href.includes('storeId=')&&href.includes('currency=YER'));
  await audit(page,card);
  await currency.fill('USD');
  await link.waitFor({timeout:30000});
  assert.ok((await link.getAttribute('href')).includes('currency=USD'));
  await page.route('**/operator/stores/*/delivery-funding*',route=>route.fulfill({
   status:403,contentType:'application/json',body:'{}'
  }));
  await page.getByRole('button',{name:'تحديث السياسات'}).click();
  await card.getByText('لا تتوفر صلاحية عرض هذه القاعدة.').waitFor({timeout:30000});
  assert.equal(await link.count(),0);
  await page.unroute('**/operator/stores/*/delivery-funding*');
  await page.getByRole('button',{name:'تحديث السياسات'}).click();
  await link.waitFor({timeout:30000});
  await link.click();
  const url=new URL(page.url().split('#')[1],origin);
  assert.equal(url.searchParams.get('view'),'delivery-funding');
  assert.equal(url.searchParams.get('currency'),'USD');
  assert.ok(url.searchParams.get('storeId'));
  await page.locator('#funding-currency').waitFor({timeout:60000});
  assert.equal(await page.locator('#funding-currency').inputValue(),'USD');
  await page.reload({waitUntil:'domcontentloaded'});
  await page.locator('#funding-currency').waitFor({timeout:60000});
  assert.equal(await page.locator('#funding-currency').inputValue(),'USD');
  console.log('PASS scoped delivery funding reference, denial, navigation, currency reload, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
