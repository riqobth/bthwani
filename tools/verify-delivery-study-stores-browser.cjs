const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');

(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {page,origin}=await login(browser,'customer');
  await page.setViewportSize({width:390,height:844});
  const response=page.waitForResponse(r=>r.url().endsWith('/development/delivery-study/stores')&&r.ok());
  const plansResponse=page.waitForResponse(r=>r.url().endsWith('/development/delivery-study')&&r.ok());
  await page.goto(origin+'/?subscriptions=1');
  const stores=await (await response).json();
  const plans=await (await plansResponse).json();
  const panel=page.getByTestId('customer-subscriptions');
  const open=panel.getByRole('button',{name:'عرض المتاجر المشمولة'}).first();
  await open.waitFor();
  await open.click();
  const hide=panel.getByRole('button',{name:'إخفاء المتاجر'}).first();
  await hide.waitFor();
  await audit(page,panel);
  const included=stores.filter(store=>plans[0].storeIds.includes(store.id));
  assert.ok(included.length>0,'Synthetic study needs included published Stores');
  const storeButton=panel.getByRole('button',{name:included[0].name,exact:true}).first();
  await storeButton.click();
  await page.getByTestId('store-handover-choice').waitFor();
  assert.match(page.url(),new RegExp('/store/'+included[0].id+'(?:[?/#]|$)'));
  await page.goBack();
  await panel.getByRole('button',{name:'عرض المتاجر المشمولة'}).first().waitFor();
  await panel.getByRole('button',{name:'عرض المتاجر المشمولة'}).first().click();
  await panel.getByRole('button',{name:'إخفاء المتاجر'}).first().click();
  // Exercise the long-list search with synthetic response data only.
  const extra=Array.from({length:6},(_,i)=>({id:String(900001+i),name:'متجر بحث تجريبي '+i}));
  await page.route('**/development/delivery-study/stores',async route=>{
   const response=await route.fetch();
   await route.fulfill({response,json:[...await response.json(),...extra]});
  });
  await page.route('**/development/delivery-study',async route=>{
   const response=await route.fetch(),plans=await response.json();
   plans[0].storeIds=[included[0].id,...extra.map(store=>store.id)];
   await route.fulfill({response,json:plans});
  });
  await page.reload();
  await panel.getByRole('button',{name:'عرض المتاجر المشمولة'}).first().click();
  await panel.getByLabel('البحث في المتاجر المشمولة').fill('متجر بحث تجريبي 3');
  await panel.getByRole('button',{name:'متجر بحث تجريبي 3',exact:true}).waitFor();
  assert.equal(await panel.getByRole('button',{name:'متجر بحث تجريبي 2',exact:true}).count(),0);
  console.log('PASS included Stores, navigation, return, RTL accessibility and search');
 }finally{await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1});
