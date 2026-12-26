// Synthetic public Store reads. No checkout or writes.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [origin]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/customer\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  const base={id:1,name:'متجر',city:'صنعاء',address:'شارع الاختبار',activity:'بقالة',
   acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:false,scheduleEnabled:false,
   openNow:true,timeZone:'Asia/Aden',weeklyHours:Array.from({length:7},()=>[])};
  await page.route(/\/public\/stores(?:\?|$)/,async route=>{
   await route.fulfill({json:Array.from({length:25},(_,i)=>({
    ...base,id:9001+i,name:'متجر '+String(i+1).padStart(2,'0'),
   }))});
  });
  await page.goto(origin+'/?browse=1');
  const cards=page.getByTestId(/^market-store-/);
  const button=name=>page.getByRole('button',{name,exact:true});
  await cards.first().waitFor();
  assert.equal(await cards.count(),12);
  await button('الصفحة التالية للمتاجر').click();
  await page.getByTestId('market-store-9013').waitFor();
  await page.getByLabel('البحث في المتاجر').fill('متجر 25');
  await page.getByTestId('market-store-9025').waitFor();
  assert.equal(await cards.count(),1);
  await page.getByLabel('البحث في المتاجر').fill('');
  await page.getByTestId('market-store-9001').waitFor();
  await page.getByLabel('البحث في المتاجر').fill('متجر');
  await button('تصفية').click();
  await button('يدعم الاستلام').click();
  await button('حسب الاسم').click();
  await button('الصفحة التالية للمتاجر').click();
  const second=page.getByTestId('market-store-9013');
  await second.waitFor();
  assert.equal(await page.getByLabel('البحث في المتاجر').inputValue(),'متجر');
  await button('يدعم الاستلام').waitFor();
  await page.route(/\/public\/stores\/9013(?:\/items)?(?:\?|$)/,async route=>{
   const path=new URL(route.request().url()).pathname;
   await route.fulfill({status:200,json:path.endsWith('/items')?[]:{...base,id:9013,name:'متجر 13'}});
  });
  await second.getByRole('button',{name:'تصفّح المتجر',exact:true}).click();
  await page.getByRole('button',{name:'العودة إلى المتاجر',exact:true}).waitFor({timeout:5000});
  await page.getByRole('button',{name:'العودة إلى المتاجر',exact:true}).click();
  await second.waitFor();
  assert.equal(await button('حسب الاسم').getAttribute('aria-selected')==='true' ||
   await button('حسب الاسم').getAttribute('aria-pressed')==='true',true);
  await second.getByRole('button',{name:'تصفّح المتجر',exact:true}).click();
  await page.waitForURL(url=>url.pathname==='/store/9013');
  await page.goBack();
  await second.waitFor();
  await page.goto(origin+'/store/9013?from=marketplace');
  await button('العودة إلى المتاجر').click();
  await page.waitForURL(url=>url.pathname==='/'&&url.searchParams.get('browse')==='1');
  await cards.first().waitFor();
  await button('حسب الاسم').click();
  await button('الصفحة التالية للمتاجر').click();
  await button('المتاح أولاً').click();
  await cards.first().waitFor();
  assert.equal(await cards.count(),12);
  console.log('Marketplace paging, search reset, ordering and return navigation passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
