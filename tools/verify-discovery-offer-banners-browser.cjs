// Verify the local synthetic Customer offer banners and their navigation.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {context,origin,page}=await login(browser,'customer');
  await page.setViewportSize({width:390,height:844});
  await page.goto(origin+'/');
  const rail=page.getByTestId('customer-discovery-offers');
  await rail.waitFor({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  const cards=rail.locator('[data-testid^="discovery-offer-"]');
  assert.ok(await cards.count()>=2,'Expected two published synthetic offer images');
  await audit(page,rail);
  if(process.env.BTHWANI_OFFER_SCREENSHOT)await rail.screenshot({path:process.env.BTHWANI_OFFER_SCREENSHOT});
  const first=cards.first();
  await first.locator('img').first().waitFor();
  const scroll=rail.getByTestId('customer-offer-manual-scroll');
  await scroll.hover();
  await page.mouse.wheel(-650,0);
  await page.waitForFunction(()=>Math.abs(document.querySelector('[data-testid="customer-offer-manual-scroll"]').scrollLeft)>0);
  await page.mouse.wheel(650,0);
  await first.getByRole('button',{name:/تكبير صورة العرض/}).click();
  await page.getByRole('button',{name:'إغلاق الصورة'}).click();
  await first.getByRole('link',{name:/فتح العرض/}).click();
  await page.waitForURL(/\/store\//,{timeout:60000});
  await page.goto(origin+'/');
  await rail.getByRole('button',{name:'كل العروض'}).click();
  await page.getByText('كل عروض التسوق',{exact:true}).waitFor({timeout:60000});
  assert.ok(await page.locator('[data-testid^="discovery-offer-"]').count()>=2);
  await audit(page,page.locator('body'));
  await context.close();
  console.log('PASS Customer RTL offer banners, manual scroll, zoom, Store navigation, gallery and axe');
 }finally{await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1});
