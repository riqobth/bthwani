// Local synthetic storefront verification. Input: [customer origin, store ID, screenshot directory].
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');

async function run(){
 const [origin,storeId,shots]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/(?:customer\.localhost|127\.0\.0\.1):\d+$/);
 assert.ok(Number.isSafeInteger(storeId)&&storeId>0);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844},deviceScaleFactor:1});
  const waitForCover=()=>page.waitForFunction(()=>Array.from(document.querySelectorAll('button[aria-label="تكبير صورة غلاف المتجر"] img'))
   .some(i=>i.complete&&i.naturalWidth>0));
  await page.goto(origin+'/store/'+storeId);
  const cards=page.getByTestId(/^market-offer-/);
  await cards.first().waitFor();
  await page.getByRole('button',{name:'تكبير صورة غلاف المتجر'}).waitFor();
  await waitForCover();
  await page.waitForFunction(()=>Array.from(document.images).some(i=>i.complete&&i.naturalWidth>0));
  if(shots)await page.screenshot({path:path.join(shots,'storefront-mobile.png'),fullPage:true});
  const first=cards.first();
  await first.getByRole('button',{name:/^تفاصيل /}).click();
  await page.getByRole('button',{name:'تكبير صورة المنتج'}).click();
  await page.getByRole('button',{name:'تصغير صورة المنتج'}).click();
  await page.getByRole('button',{name:'إغلاق التفاصيل'}).click();
  await first.getByRole('button',{name:/^إضافة /}).click();
  await first.getByLabel(/^كمية /).waitFor();
  await page.getByRole('button',{name:'عرض فاتورة المتجر'}).click();
  await page.getByText('سلة المتجر',{exact:true}).waitFor();
  await page.setViewportSize({width:1280,height:900});
  if(shots)await page.screenshot({path:path.join(shots,'storefront-invoice-wide.png')});
  await page.goto(origin+'/store/'+storeId);
  await cards.first().waitFor();
  await waitForCover();
  if(shots)await page.screenshot({path:path.join(shots,'storefront-wide.png'),fullPage:true});
  await page.goto(origin+'/');
  await page.setViewportSize({width:390,height:844});
  await page.getByText('متجر النخيل',{exact:true}).first().waitFor();
  await page.getByRole('button',{name:'فتح متجر النخيل'}).first().waitFor();
  await page.waitForFunction(()=>Array.from(document.querySelectorAll('button[aria-label="فتح متجر النخيل"] img'))
   .some(i=>i.complete&&i.naturalWidth>0));
  const shelf=page.getByTestId('marketplace-product-shelf');
  await shelf.getByRole('button',{name:/^فتح المنتج /}).first().waitFor();
  await page.waitForFunction(()=>Array.from(document.querySelectorAll('[data-testid="marketplace-product-shelf"] img'))
   .some(i=>i.complete&&i.naturalWidth>0));
  if(shots)await page.screenshot({path:path.join(shots,'discovery-mobile.png'),fullPage:true});
  await shelf.getByRole('button',{name:'عرض منتجات التصنيف'}).click();
  await page.getByTestId('marketplace-product-search').waitFor();
  await page.goto(origin+'/');
  await shelf.getByRole('button',{name:/^فتح المنتج /}).first().waitFor();
  await shelf.getByRole('button',{name:/^فتح المنتج /}).first().click();
  await page.getByRole('dialog',{name:'تفاصيل المنتج'}).waitFor();
  await page.getByRole('button',{name:'إغلاق التفاصيل'}).click();
  console.log('PASS storefront mobile/wide, image enlargement, cart, discovery and product shelf');
 }finally{await browser.close()}
}
run().catch(error=>{console.error(error.message);process.exitCode=1});
