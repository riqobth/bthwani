// Synthetic public Store reads. No checkout or writes.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {expect}=require('playwright/test');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [origin]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/customer\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850},permissions:['geolocation'],geolocation:{latitude:15,longitude:44}});
  const base={id:1,categoryId:2,name:'متجر',city:'صنعاء',address:'شارع الاختبار',activity:'بقالة',
   acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,storeDeliveryEnabled:true,platformDeliveryEnabled:false,scheduleEnabled:false,
   openNow:true,timeZone:'Asia/Aden',weeklyHours:Array.from({length:7},()=>[])};
  const areas=[
   {cityId:1,countryCode:'YE',cityName:'صنعاء',serviceAreaId:7,serviceAreaName:'المدينة'},
   {cityId:1,countryCode:'YE',cityName:'صنعاء',serviceAreaId:8,serviceAreaName:'التحرير'},
   {cityId:2,countryCode:'YE',cityName:'عدن',serviceAreaId:9,serviceAreaName:'المعلا'},
  ];
  await page.route(/\/discovery-categories(?:\?|$)/,route=>route.fulfill({json:[
   {id:1,nameAr:'مطاعم',icon:'restaurant',destination:'stores',active:true,revision:'1',sortOrder:10},
   {id:2,nameAr:'بقالات',icon:'groceries',destination:'stores',active:true,revision:'1',sortOrder:20},
   ...[
    ['وصل لي','parcel','parcels'],['حلويات','bakery','stores'],['خضروات وفواكه','produce','stores'],
    ['لحوم','meat','stores'],['صيدليات','pharmacy','stores'],['ملابس','clothing','stores'],
    ['إلكترونيات','electronics','stores'],['عطور','perfume','stores'],['إكسسوارات','accessories','stores'],
    ['قرطاسيات','stationery','stores'],['منظفات','cleaning','stores'],['هدايا','gift','stores'],
    ['عسل','honey','stores'],['منزلية','household','stores'],['رحلات','ride','rides'],
   ].map(([nameAr,icon,destination],index)=>({id:index+3,nameAr,icon,destination,active:true,revision:'1',sortOrder:(index+3)*10})),
  ]}));
  await page.route(/\/public\/stores(?:\?|$)/,async route=>{
   await route.fulfill({json:Array.from({length:25},(_,i)=>({
    ...base,id:9001+i,name:`متجر ${String(i+1).padStart(2,'0')}`,categoryId:i===24?1:2,activity:i===24?'مطاعم':base.activity,
    serviceAreas:[areas[i<12?0:i<24?1:2]],
    publishedAt:new Date(Date.UTC(2026,0,i+1)).toISOString().replace('.000Z','Z'),
    discoveryLocation:{latitude:15,longitude:44+(25-i)*0.01},
   }))});
  });
  let areasFail=false;
  await page.route(/\/public\/service-areas(?:\?|$)/,route=>route.fulfill(areasFail?
   {status:503,json:{code:'unavailable'}}:{json:areas}));
  await page.goto(`${origin}/`);
  const button=name=>page.getByRole('button',{name,exact:true});
  const location=()=>page.getByRole('button',{name:/^اختيار موقع التصفح/});
  const locationDialog=page.getByRole('dialog');
  await button('تصفية المتاجر المفضلة').click();
  await page.getByText('سجّل الدخول لعرض متاجرك المفضلة.',{exact:true}).waitFor();
  await button('تسجيل الدخول').click();
  await page.waitForURL(url=>url.searchParams.get('account')==='1');
  await page.goto(`${origin}/`);
  await location().click();
  await locationDialog.getByRole('button',{name:'صنعاء',exact:true}).click();
  await locationDialog.waitFor({state:'hidden'});
  await page.waitForURL(url=>url.searchParams.get('browse')==='1');
  await page.getByRole('button',{name:/^اختيار موقع التصفح · صنعاء · كل مناطق التوصيل/}).waitFor();
  await button('تصفية').click();
  await expect(button('صنعاء')).toHaveAttribute('aria-pressed','true');
  await page.getByLabel('البحث في المتاجر').fill('متجر 13');
  await page.getByTestId('market-store-9013').waitFor();
  await page.getByLabel('البحث في المتاجر').fill('');
  await button('صنعاء — المدينة').click();
  await expect(button('صنعاء')).toHaveAttribute('aria-pressed','false');
  await page.getByLabel('البحث في المتاجر').fill('متجر 13');
  await page.getByText('لا توجد متاجر مطابقة للبحث أو التصفية الحالية.',{exact:true}).waitFor();
  await button('عدن').click();
  await page.getByLabel('البحث في المتاجر').fill('متجر 25');
  await page.getByTestId('market-store-9025').waitFor();
  await button('إلغاء التصفية').click();
  await page.getByRole('button',{name:/^اختيار موقع التصفح · اختر الموقع/}).waitFor();
  await page.goto(`${origin}/`);
  await location().click();
  await locationDialog.getByRole('button',{name:'صنعاء — المدينة',exact:true}).click();
  await locationDialog.waitFor({state:'hidden'});
  await page.waitForURL(url=>url.searchParams.get('browse')==='1');
  await page.getByRole('button',{name:/^اختيار موقع التصفح · صنعاء/}).waitFor();
  await button('تصفية').click();
  const areaFilter=button('صنعاء — المدينة');
  await expect(areaFilter).toHaveAttribute('aria-pressed','true');
  await areaFilter.click();
  await page.getByRole('button',{name:/^اختيار موقع التصفح · اختر الموقع/}).waitFor();
  await areaFilter.click();
  await page.getByRole('button',{name:/^اختيار موقع التصفح · صنعاء/}).waitFor();
  await location().click();
  await locationDialog.getByRole('button',{name:'إلغاء تحديد الموقع'}).click();
  areasFail=true;
  await location().click();
  await locationDialog.getByText('تعذر تحميل مناطق التوصيل.',{exact:true}).waitFor();
  areasFail=false;
  await locationDialog.getByRole('button',{name:'إعادة تحميل المواقع'}).click();
  await locationDialog.getByRole('button',{name:'صنعاء — المدينة',exact:true}).waitFor();
  await locationDialog.getByRole('button',{name:'إغلاق اختيار الموقع'}).click();
  await page.goto(`${origin}/`);
  await button('كل التصنيفات').click();
  const dialog=page.getByRole('dialog');
  await dialog.getByRole('button',{name:'وصل لي',exact:true}).waitFor();
  const tiles=await Promise.all(['مطاعم','بقالات','وصل لي'].map(name=>dialog.getByRole('button',{name,exact:true}).boundingBox()));
  assert.ok(tiles.every(tile=>tile&&Math.abs(tile.y-tiles[0].y)<2),'first three categories share a row');
  if(process.env.BTHWANI_CATEGORY_PREVIEW){
   await page.getByRole('dialog').waitFor();
   await page.screenshot({path:process.env.BTHWANI_CATEGORY_PREVIEW});
  }
  await page.getByRole('dialog').getByRole('button',{name:'إغلاق التصنيفات',exact:true}).click();
  await page.getByRole('dialog').waitFor({state:'hidden'});
  await button('كل التصنيفات').click();
  await page.getByRole('dialog').getByRole('button',{name:'مطاعم',exact:true}).click();
  await page.getByRole('dialog').waitFor({state:'hidden'});
  await page.getByTestId('market-store-9025').waitFor();
  assert.equal(await page.getByTestId(/^market-store-/).count(),1);
  await button('إلغاء التصفية').click();
  await page.goto(`${origin}/?browse=1`);
  const cards=page.getByTestId(/^market-store-/);
  await cards.first().waitFor();
  assert.equal(await cards.count(),12);
  await button('الأقرب').click();
  await page.getByRole('dialog').getByRole('button',{name:'استخدام موقع الجهاز للترتيب'}).click();
  await page.getByTestId('market-store-9025').waitFor();
  await page.getByText('المسافة من موقع الجهاز · خط مستقيم تقريبي',{exact:true}).waitFor();
  await button('الصفحة التالية للمتاجر').click();
  await page.getByTestId('market-store-9013').waitFor();
  await button('إلغاء موقع الترتيب').click();
  await page.getByTestId('market-store-9001').waitFor();
  await button('الأحدث نشرًا').click();
  await page.getByTestId('market-store-9025').waitFor();
  await expect(button('الأحدث نشرًا')).toHaveAttribute('aria-pressed','true');
  await button('الصفحة التالية للمتاجر').click();
  await page.getByTestId('market-store-9013').waitFor();
  await button('الترتيب الافتراضي').click();
  await page.getByTestId('market-store-9001').waitFor();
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
  await page.goto(`${origin}/store/9013?from=marketplace`);
  await button('العودة إلى المتاجر').click();
  await page.waitForURL(url=>url.pathname==='/'&&url.searchParams.get('browse')==='1');
  await cards.first().waitFor();
  await button('حسب الاسم').click();
  await button('الصفحة التالية للمتاجر').click();
  await button('المتاح أولاً').click();
  await cards.first().waitFor();
  assert.equal(await cards.count(),12);
  await page.route(/\/public\/marketplace-offers(?:\?|$)/,route=>route.fulfill({json:[]}));
  await page.getByLabel('البحث في المتاجر').fill('بحث تجريبي');
  const searchRequest=page.waitForRequest(request=>new URL(request.url()).pathname==='/public/marketplace-offers');
  await button('البحث عن منتج').click();
  await searchRequest;
  assert.equal(await page.getByLabel('البحث عن منتج في جميع المتاجر').inputValue(),'بحث تجريبي');
  await page.getByLabel('البحث عن منتج في جميع المتاجر').fill('بحث آخر');
  await button('بحث المتاجر').click();
  assert.equal(await page.getByLabel('البحث في المتاجر').inputValue(),'بحث آخر');
  await button('البحث عن منتج').click();
  await page.getByLabel('البحث عن منتج في جميع المتاجر').fill('بحث تجريبي');
  await button('بحث في كل المتاجر').click();
  await page.getByText('لا توجد منتجات مطابقة في المتاجر المشاركة.',{exact:true}).waitFor();
  await button('فتح وصل لي').click();
  await page.waitForURL(url=>url.pathname==='/'&&url.searchParams.get('parcels')==='1');
  assert.equal(new URL(page.url()).searchParams.has('q'),false);
  await page.setViewportSize({width:1280,height:900});
  await page.goto(`${origin}/`);
  const categories=button('كل التصنيفات');
  await categories.focus();
  await page.keyboard.press('Enter');
  await page.getByRole('dialog').waitFor();
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
  await page.keyboard.press('Escape');
  await page.getByRole('dialog').waitFor({state:'hidden'});
  await page.setViewportSize({width:320,height:750});
  await page.goto(`${origin}/`);
  await button('إشعارات الطلبات').waitFor();
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'narrow header fits');
  await button('إشعارات الطلبات').click();
  await page.waitForURL(url=>url.searchParams.get('orders')==='1');
  await page.goto(`${origin}/`);
  await button('الدعم').click();
  await page.waitForURL(url=>url.searchParams.get('support')==='1');
  console.log('Marketplace search, paging, responsive navigation, utilities and keyboard dialog passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
