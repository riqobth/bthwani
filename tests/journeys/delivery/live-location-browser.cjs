const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const fs=require('node:fs');
const assert=require('node:assert/strict');
(async()=>{
 const [origin,[email,password],id]=JSON.parse(fs.readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 const locationPath=`/delivery-locations/${id}`;
 const locationRoute=`**${locationPath}`;
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await page.clock.install();
  await serveFixtureRole(page,origin,'customer');
  await coverage.start(page,'customer',origin);
  await page.goto(`${origin}/?order=${id}`);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByRole('button',{name:'عرض موقع الكابتن',exact:true}).click();
  const coordinates=page.getByText('12.80000, 45.00000',{exact:true});
  await coordinates.waitFor();
  await page.getByRole('button',{name:'إغلاق تتبع الموقع',exact:true}).click();
  await coordinates.waitFor({state:'hidden'});
  await page.route(locationRoute,route=>route.fulfill({json:{
   latitude:12.8,longitude:45,updatedAt:new Date(Date.now()-88000).toISOString()
  }}));
  await page.getByRole('button',{name:'عرض موقع الكابتن',exact:true}).click();
  await coordinates.waitFor();
  await page.getByText('الموقع غير متاح حاليًا.',{exact:true}).waitFor();
  await coordinates.waitFor({state:'hidden'});
  await page.getByRole('button',{name:'إغلاق تتبع الموقع',exact:true}).click();
  await page.unroute(locationRoute);
  await page.route(locationRoute,route=>route.fulfill({status:404,contentType:'application/json',body:'{}'}));
  await page.getByRole('button',{name:'عرض موقع الكابتن',exact:true}).click();
  await page.getByText('الموقع غير متاح حاليًا.',{exact:true}).waitFor();
  assert.equal(await coordinates.count(),0);
  console.log('PASS authenticated location, close and unavailable recovery');

  await page.unroute(locationRoute);
  await page.getByRole('button',{name:'العودة إلى طلباتي',exact:true}).click();
  const order=page.getByTestId(`customer-history-order-${id}`);
  const matchesLocation=request=>new URL(request.url()).pathname===locationPath&&request.method()==='GET';
  const openHistoryTracking=async()=>{
   const request=page.waitForResponse(response=>matchesLocation(response.request()));
   await order.getByRole('button',{name:'عرض موقع الكابتن',exact:true}).click();
   assert.equal((await request).status(),200);
   await order.getByText('12.80000, 45.00000',{exact:true}).waitFor();
  };
  await openHistoryTracking();
  const search=page.getByLabel('البحث في طلبات الصفحة',{exact:true});
  await search.fill('لا يوجد صنف بهذا الاسم');
  await order.waitFor({state:'hidden'});
  const assertNoTrackingRead=async()=>{
   const unexpected=page.waitForRequest(matchesLocation,{timeout:1000})
    .then(()=>true,error=>{if(error.name!=='TimeoutError')throw error;return false});
   await page.clock.fastForward(16000);
   assert.equal(await unexpected,false,'hidden or closed tracking must not request location');
  };
  await assertNoTrackingRead();
  await search.fill('');
  await order.getByRole('button',{name:'عرض موقع الكابتن',exact:true}).waitFor();
  assert.equal(await order.getByText('12.80000, 45.00000',{exact:true}).count(),0);
  await assertNoTrackingRead();
  await openHistoryTracking();
  console.log('PASS filtered order stops tracking; revealing the order requires explicit reopen');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
})().catch(e=>{console.error(e.message);process.exitCode=1});
