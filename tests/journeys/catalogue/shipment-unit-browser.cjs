const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
async function verify(){
 const [origin,email,password,storeName,store,item,shipment]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  await serveFixtureRole(page,origin,'merchant');
  await coverage.start(page,'merchant',origin);await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await openMerchantSection(page,'المنتجات والمخزون',storeName);
  const row=page.getByTestId('catalog-offer-'+item);
  await row.getByRole('button',{name:'تحرير العرض — صنف وحدة الشحنة',exact:true}).click();
  await row.getByLabel('وحدة العرض المعدّلة').fill('كيس');
  await row.getByLabel('كمية العرض المعدّلة').fill('6');
  const endpoint=origin+'/stores/'+store+'/items/'+item;
  const response=page.waitForResponse(r=>r.url()===endpoint&&r.request().method()==='PUT');
  await row.getByRole('button',{name:'حفظ تعديل العرض',exact:true}).click();
  assert.equal((await response).status(),409);
  await row.getByText('لم يُقبل التعديل. راجع الوحدة والحجوزات والشحنات المفتوحة والعروض المشتركة أو حدّث المتجر.').waitFor();
  const resolution=await page.request.post(endpoint+'/stock/shipments',{
   headers:{Origin:origin},data:{requestId:require('node:crypto').randomUUID(),action:'loss',
    shipmentId:shipment,quantity:4,reference:'فقد موثق'}});
  assert.equal(resolution.status(),200);
  const retry=page.waitForResponse(r=>r.url()===endpoint&&r.request().method()==='PUT');
  await row.getByRole('button',{name:'حفظ تعديل العرض',exact:true}).click();
  assert.equal((await retry).status(),200);
  await row.getByRole('button',{name:'تحرير العرض — صنف وحدة الشحنة',exact:true}).waitFor();
  console.log('PASS Merchant unit conflict and shipment resolution recovery');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
}
verify().catch(e=>{console.error('Shipment unit browser:',e.message);process.exitCode=1});
