const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openMerchantSettings}=require('../_shared/merchant-navigation.cjs');

(async()=>{
 const [origin,login,id,name,cityName,cityId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:1100,height:850}});
  await serveFixtureRole(page,origin,'merchant');
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(login[0]);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(login[1]);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await openMerchantSettings(page,'ساعات العمل',name);
  await page.getByRole('button',{name:new RegExp(cityName)}).click();
  await page.getByRole('button',{name:'إيقاف جميع الطلبات خارج ساعات المنصة',exact:true}).click();
  const saved=page.waitForResponse(r=>new URL(r.url()).pathname===`/stores/${id}/availability`&&r.request().method()==='PUT');
  await page.getByRole('button',{name:'حفظ مدينة المتجر وسياسة الإغلاق',exact:true}).click();
  const response=await saved;
  assert.equal(response.status(),200);
  assert.equal(response.request().postDataJSON().platformCityId,cityId);
  assert.equal(response.request().postDataJSON().outsidePlatformHoursPolicy,'all_orders');
  const body=await response.json();
  assert.equal(body.platformCityId,cityId);
  assert.equal(body.outsidePlatformHoursPolicy,'all_orders');
  await page.getByText('تم حفظ مدينة المتجر وسياسة الإغلاق.',{exact:true}).waitFor();
  console.log('PASS Merchant selects and saves canonical city and outside-hours policy');
 }finally{await browser.close()}
})().catch(error=>{console.error(error.message);process.exitCode=1});
