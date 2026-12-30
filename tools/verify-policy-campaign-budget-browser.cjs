// Verify the read-only campaign budget reference against the local synthetic market.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 let cleanup;
 try{
  const merchant=await login(browser,'merchant'),operator=await login(browser,'operator');
  const stores=await merchant.context.request.get(merchant.origin+'/stores');
  const scope=stores.headers()['x-merchant-context'];assert.ok(scope);
  const store=(await stores.json()).find(s=>s.name==='مخبز التجربة');assert.ok(store);
  const headers={'X-Merchant-Context':scope,Origin:merchant.origin};
  const code='CAP'+Date.now().toString(36).toUpperCase(),title='ميزانية '+code;
  const coupon=await merchant.context.request.post(merchant.origin+'/stores/'+store.id+'/coupons',{
   headers,data:{code,title,discountType:'percent_bps',discountValue:500,minSubtotalMinor:0,active:true}});
  assert.equal(coupon.status(),201);
  const now=Date.now();
  const created=await merchant.context.request.post(merchant.origin+'/stores/'+store.id+'/marketing/campaigns',{
   headers,data:{couponId:(await coupon.json()).id,title,startsAt:new Date(now-60000).toISOString(),
    endsAt:new Date(now+86400000).toISOString(),platformOptIn:true,budgetCapMinor:25000,budgetCurrency:'YER'}});
  assert.equal(created.status(),201);
  const campaign=await created.json();
  cleanup=async()=>{
   const stopped=await merchant.context.request.post(merchant.origin+'/stores/'+store.id+'/marketing/campaigns/'+campaign.id+'/state',{
    headers,data:{revision:campaign.revision,enabled:false,platformOptIn:false}});
   assert.ok(stopped.ok(),'Stop synthetic campaign '+stopped.status());
  };
  const {page,origin}=operator;
  await page.goto(origin+'/#/policies');
  const card=page.locator('.ant-card').filter({hasText:'سقف ميزانية الحملات'}).first();
  const selector=card.getByRole('combobox',{name:'حملة الميزانية'});
  await selector.waitFor({timeout:60000});await selector.click();
  await page.locator('.ant-select-dropdown:visible .ant-select-item-option').filter({hasText:title}).click();
  const link=card.getByRole('link',{name:'فتح الحملة في إدارة التسويق'});
  await link.waitFor();
  assert.ok((await link.getAttribute('href')).includes('campaign='+campaign.id));
  await card.getByText(/السقف ·/).waitFor();await audit(page,card);
  await page.route('**/operator/marketing/campaigns',route=>route.fulfill({status:403,contentType:'application/json',body:'{}'}));
  await page.getByRole('button',{name:'تحديث السياسات'}).click();
  await card.getByText('لا تتوفر صلاحية عرض هذه القاعدة.').waitFor();
  assert.equal(await link.count(),0);
  await page.unroute('**/operator/marketing/campaigns');
  await page.getByRole('button',{name:'تحديث السياسات'}).click();await link.waitFor();
  await link.click();await page.getByRole('row').filter({hasText:title}).waitFor({timeout:60000});
  await page.getByRole('row').filter({hasText:title}).getByText(/من/).waitFor();
  await page.reload();await page.getByRole('row').filter({hasText:title}).waitFor({timeout:60000});
  assert.equal(new URL(page.url().split('#')[1],origin).searchParams.get('campaign'),String(campaign.id));
  console.log('PASS campaign budget readback, denial, navigation, reload, RTL and axe');
 }finally{try{if(cleanup)await cleanup()}finally{await browser.close()}}
})().catch(e=>{console.error(e);process.exitCode=1});
