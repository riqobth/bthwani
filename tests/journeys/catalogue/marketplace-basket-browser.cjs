const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
async function verify(){
 const [origin,storeId,itemId,title,targetId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await serveFixtureRole(page,origin,'customer');
  await coverage.start(page,'customer',origin);
  await page.goto(origin+'/store/'+storeId);
  await page.getByLabel('إضافة '+title,{exact:true}).click();
  await page.getByTestId('store-cart-summary-bar').waitFor();
  await page.getByRole('button',{name:'مقارنة السلة بمتاجر أخرى',exact:true}).click();
  const compare=page.getByRole('button',{name:'بدء المقارنة',exact:true});
  await page.route('**/basket-marketplace-comparison',route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
  await compare.click();
  await page.getByText('تعذرت المقارنة. أعد المحاولة.',{exact:true}).waitFor();
  const response=page.waitForResponse(r=>r.url().endsWith('/basket-marketplace-comparison')&&r.request().method()==='POST');
  await compare.click();
  const r=await response;assert.equal(r.status(),200);
  const result=await r.json();assert.equal(result.source[0].id,itemId);
  assert.equal(result.stores[0].storeId,targetId);
  await page.getByRole('button',{name:'فتح متجر متجر المقارنة',exact:true}).waitFor();
  await page.getByRole('button',{name:'إخفاء السلة',exact:true}).click();
  await page.getByRole('button',{name:'مراجعة السلة',exact:true}).click();
  assert.ok(await page.getByRole('button',{name:'مقارنة السلة بمتاجر أخرى',exact:true}).isVisible());
  await page.getByRole('button',{name:'فتح متجر متجر المقارنة',exact:true}).click();
  await page.waitForURL('**/store/'+targetId);
  assert.equal(await page.getByTestId('store-cart-summary-bar').count(),0);
  // Search uses the same published Store records with synthetic display names.
  await page.route(/\/public\/stores(?:\?|$)/,async route=>{
   const response=await route.fetch(),stores=await response.json();
   await route.fulfill({response,json:stores.map(store=>({...store,
    name:store.id===storeId?'سوق عدن':store.id===targetId?'عَدَن':store.name
   }))});
  });
  await coverage.checkpoint(page);await page.goto(origin+'/?browse=1');
  await page.getByLabel('البحث في المتاجر',{exact:true}).fill('عدن');
  const cards=page.getByTestId(/^market-store-/);
  await page.getByTestId('market-store-'+targetId).waitFor();
  await page.getByTestId('market-store-'+storeId).waitFor();
  await page.waitForFunction(id=>document.querySelector('[data-testid^="market-store-"]')?.getAttribute('data-testid')==='market-store-'+id,targetId);
  assert.equal(await cards.first().getAttribute('data-testid'),'market-store-'+targetId);
  await page.getByLabel('البحث في المتاجر',{exact:true}).fill('غير موجود هنا');
  await cards.first().waitFor({state:'hidden'});
  console.log('PASS customer basket comparison, retry, navigation and Arabic Store ranking');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
}
verify().catch(e=>{console.error(e);process.exitCode=1});
