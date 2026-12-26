const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
async function run(){
 const [origin,[email,password]]=JSON.parse(readFileSync(0,'utf8'));
 const live=process.env.BTHWANI_LIVE_DIRECTIONS==='1';
 assert.match(origin,live?/^http:\/\/captain\.localhost:[0-9]+$/:/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser(),coverage=new BrowserCoverage();
 try{
  const context=await browser.newContext({viewport:{width:420,height:850}});
  const page=await context.newPage();
  if(!live){
   await serveFixtureRole(page,origin,'captain');
   await coverage.start(page,'captain',origin);
  }
  const task={orderId:901,storeId:42,revision:'1',stage:'authorized',
   pickupLocation:{name:'متجر تجريبي',city:'صنعاء',address:'شارع الاختبار'},
   deliveryDestination:{serviceAreaId:1,address:'عنوان تجريبي',cityName:'عدن',serviceAreaName:'المنطقة',recipientName:'مستلم تجريبي'}};
  await page.route(u=>u.pathname==='/orders/deliveries',async route=>{
   const response=await route.fetch();
   await route.fulfill({response,json:[task]});
  });
  let external;
  await context.route('https://www.google.com/maps/**',async route=>{
   external=route.request().url();
   await route.fulfill({contentType:'text/plain',body:'Synthetic directions test'});
  });
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const directions=page.getByRole('button',{name:'الاتجاهات إلى نقطة الاستلام',exact:true});
  await directions.waitFor({timeout:15000});
  assert.equal(external,undefined);
  await directions.click();
  await page.getByRole('button',{name:'إلغاء',exact:true}).click();
  assert.equal(external,undefined);
  await directions.click();
  if(process.env.BTHWANI_DIRECTIONS_SCREENSHOT)await page.screenshot({path:process.env.BTHWANI_DIRECTIONS_SCREENSHOT});
  const opened=context.waitForEvent('page');
  await page.getByRole('button',{name:'مشاركة العنوان وفتح الخرائط',exact:true}).click();
  const popup=await opened;
  await popup.waitForLoadState();
  assert.ok(external);
  assert.equal(new URL(external).searchParams.get('destination'),'شارع الاختبار، صنعاء');
  assert.equal(external.includes(encodeURIComponent('مستلم تجريبي')),false);
  await popup.close();
  // Historical missions may have no published pickup snapshot. Confirm the
  // actual handoff explicitly and invalidate confirmation on revision changes.
  delete task.pickupLocation;
  await page.getByRole('button',{name:'تحديث الآن',exact:true}).click();
  const pickup=page.getByRole('button',{name:'استلمت الطلب من المتجر',exact:true});
  const confirmPickup=page.getByRole('button',{name:'أكدت الموقع مع المتجر واستلمت الطلب',exact:true});
  const writes=[];
  const pickupRoute=u=>u.pathname==='/orders/901/delivery';
  await page.route(pickupRoute,async route=>{
   writes.push(route.request().postDataJSON());await route.fulfill({status:409,body:'conflict'});
  });
  await pickup.click();
  await page.getByText('تواصل مع المتجر وتحقق من نقطة الاستلام واستلام الطلب فعليًا قبل المتابعة.',{exact:true}).waitFor();
  assert.deepEqual(writes,[]);
  await page.getByRole('button',{name:'رجوع',exact:true}).click();
  await pickup.click();task.revision='2';
  await page.getByRole('button',{name:'تحديث الآن',exact:true}).click();
  await pickup.waitFor();assert.equal(await confirmPickup.count(),0);
  await pickup.click();
  const rejected=page.waitForResponse(r=>new URL(r.url()).pathname==='/orders/901/delivery'&&r.status()===409);
  await confirmPickup.click();await rejected;
  assert.deepEqual(writes,[{action:'pickup',revision:'2'}]);
  await page.unroute(pickupRoute);
  task.pickupLocation={name:'متجر تجريبي',city:'صنعاء',address:'شارع الاختبار'};
  await page.getByRole('button',{name:'تحديث الآن',exact:true}).click();
  await directions.waitFor();
  await directions.click();
  task.stage='picked_up';
  delete task.pickupLocation;
  task.handoffCode='1234abcd';
  await page.getByRole('button',{name:'تحديث الآن',exact:true}).click();
  const delivery=page.getByRole('button',{name:'الاتجاهات إلى نقطة التسليم',exact:true});
  await delivery.waitFor();
  assert.equal(await page.getByRole('button',{name:'مشاركة العنوان وفتح الخرائط',exact:true}).count(),0);
  external=undefined;
  await delivery.click();
  const deliveryOpened=context.waitForEvent('page');
  await page.getByRole('button',{name:'مشاركة العنوان وفتح الخرائط',exact:true}).click();
  const deliveryPopup=await deliveryOpened;
  await deliveryPopup.waitForLoadState();
  assert.equal(new URL(external).searchParams.get('destination'),'عنوان تجريبي، المنطقة، عدن');
  assert.equal(external.includes(encodeURIComponent('مستلم تجريبي')),false);
  console.log('PASS Captain directions confirmation and synthetic map handoff');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
run().catch(error=>{console.error(error);process.exitCode=1});
