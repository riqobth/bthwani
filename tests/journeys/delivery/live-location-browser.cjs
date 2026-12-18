const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const fs=require('node:fs');
const assert=require('node:assert/strict');
(async()=>{
 const [origin,[email,password],id]=JSON.parse(fs.readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await serveFixtureRole(page,origin,'customer');
  await page.goto(origin+'/?order='+id);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByRole('button',{name:'عرض موقع الكابتن',exact:true}).click();
  const coordinates=page.getByText('12.80000, 45.00000',{exact:true});
  await coordinates.waitFor();
  await page.getByRole('button',{name:'إغلاق تتبع الموقع',exact:true}).click();
  await coordinates.waitFor({state:'hidden'});
  await page.route('**/delivery-locations/'+id,route=>route.fulfill({json:{
   latitude:12.8,longitude:45,updatedAt:new Date(Date.now()-88000).toISOString()
  }}));
  await page.getByRole('button',{name:'عرض موقع الكابتن',exact:true}).click();
  await coordinates.waitFor();
  await page.getByText('الموقع غير متاح حاليًا.',{exact:true}).waitFor();
  await coordinates.waitFor({state:'hidden'});
  await page.getByRole('button',{name:'إغلاق تتبع الموقع',exact:true}).click();
  await page.unroute('**/delivery-locations/'+id);
  await page.route('**/delivery-locations/'+id,route=>route.fulfill({status:404,contentType:'application/json',body:'{}'}));
  await page.getByRole('button',{name:'عرض موقع الكابتن',exact:true}).click();
  await page.getByText('الموقع غير متاح حاليًا.',{exact:true}).waitFor();
  assert.equal(await coordinates.count(),0);
  console.log('PASS authenticated location, close and unavailable recovery');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
