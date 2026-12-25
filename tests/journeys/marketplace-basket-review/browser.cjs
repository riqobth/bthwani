const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
(async()=>{
 const {store,target,items}=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await page.goto('http://customer.localhost:60279/store/'+store);
  for(const item of items)await page.getByLabel('إضافة '+item.title,{exact:true}).click({timeout:30000});
  await page.getByRole('button',{name:'مقارنة السلة بمتاجر أخرى',exact:true}).click();
  const compare=page.getByRole('button',{name:'بدء المقارنة',exact:true});
  await page.route('**/basket-marketplace-review',route=>route.fulfill({status:503,json:{code:'unavailable'}}),{times:1});
  await compare.click();
  await page.getByText('تعذرت المقارنة. أعد المحاولة.',{exact:true}).waitFor();
  const response=page.waitForResponse(r=>r.url().endsWith('/basket-marketplace-review')&&r.request().method()==='POST');
  await compare.click();
  const read=await response;
  assert.equal(read.status(),200);
  const value=await read.json(),other=value.stores.find(x=>x.storeId===target);
  assert.ok(other);assert.equal(other.subtotalMinor,null);assert.equal(other.matchedSubtotalMinor,80);
  assert.deepEqual(other.items.map(x=>x.status),['matched','missing','unidentified']);
  await page.getByText('المقارنة غير مكتملة',{exact:false}).waitFor();
  await page.getByText('التوصيل والخصومات غير محسوبين هنا',{exact:false}).waitFor();
  if(process.env.BTHWANI_BASKET_SCREENSHOT){
   await page.getByText('المقارنة غير مكتملة',{exact:false}).scrollIntoViewIfNeeded();
   await page.screenshot({path:process.env.BTHWANI_BASKET_SCREENSHOT});
  }
  await page.getByRole('button',{name:'فتح متجر متجر مقارنة السلة الثاني',exact:true}).click();
  await page.waitForURL('**/store/'+target);
  for(const width of [320,390,1100]){
   await page.setViewportSize({width,height:844});
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
  }
  console.log('PASS Customer partial basket, missing identities, failure recovery and navigation');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
