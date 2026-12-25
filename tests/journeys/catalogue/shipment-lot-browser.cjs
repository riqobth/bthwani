const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
async function verify(){
 const [origin,email,password,storeName,itemId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  await serveFixtureRole(page,origin,'merchant');
  await coverage.start(page,'merchant',origin);await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const inspect=async()=>{
   await openMerchantSection(page,'المنتجات والمخزون',storeName);
   const row=page.getByTestId('catalog-offer-'+itemId);
   await row.getByRole('button',{name:'عرض المخزون — صنف شحنة',exact:true}).click();
   return row.getByTestId('stock-shipments');
  };
  let panel=await inspect();
  await panel.getByRole('button',{name:'عرض الشحنات',exact:true}).click();
  const row=panel.getByText(/شحنة اختبار · متبقٍ/).locator('..');
  await row.getByRole('button',{name:'تسجيل وصول',exact:true}).click();
  await panel.getByRole('button',{name:/B · .* · 3 قطعة/}).click();
  await panel.getByLabel('كمية حركة الشحنة').fill('١');
  await panel.getByLabel('مرجع حركة الشحنة أو سبب الفرق').fill('وصول الدفعة ب');
  const confirm=panel.getByRole('button',{name:'مراجعة حركة الشحنة',exact:true});
  await confirm.click();
  let input,result;
  const path=u=>u.pathname.endsWith('/stock/shipments');
  await page.route(path,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   input=route.request().postDataJSON();const response=await route.fetch();
   assert.equal(response.status(),200);result=await response.json();await route.abort();
  });
  await panel.getByRole('button',{name:'تأكيد حركة الشحنة',exact:true}).click();
  await panel.getByText('تعذر تأكيد الحركة. أعد التحقق من الطلب نفسه.',{exact:true}).waitFor();
  assert.ok(input.lotId);await page.unroute(path);await coverage.checkpoint(page);await page.reload();panel=await inspect();
  const response=page.waitForResponse(r=>path(new URL(r.url()))&&r.request().method()==='POST');
  await panel.getByRole('button',{name:'إعادة التحقق من حركة الشحنة',exact:true}).click();
  const replay=await response;assert.deepEqual(replay.request().postDataJSON(),input);assert.deepEqual(await replay.json(),result);
  await panel.getByRole('button',{name:'عرض الشحنات',exact:true}).click();
  const current=panel.getByText(/شحنة اختبار · متبقٍ/).locator('..');
  await current.getByRole('button',{name:'سجل الشحنة',exact:true}).click();
  await current.getByText(new RegExp('تسجيل وصول · 1 · وصول الدفعة ب.*'+input.lotId)).waitFor();
  console.log('PASS Merchant selects actual shipment lot and recovers a lost response');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
}
verify().catch(e=>{console.error('Shipment lot browser:',e.message);process.exitCode=1});
