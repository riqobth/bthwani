const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [origin,email,password,storeName,itemId,branchName]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  await serveFixtureRole(page,origin,'merchant');
  await coverage.start(page,'merchant',origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const inspect=async()=>{
   await openMerchantSection(page,'المنتجات والمخزون',storeName);
   const row=page.getByTestId('catalog-offer-'+itemId);
   await row.getByRole('button',{name:'عرض المخزون — خبز بر',exact:true}).click();
   return row.getByTestId('stock-shipments');
  };
  let panel=await inspect();
  await panel.getByRole('button',{name:'عرض الشحنات',exact:true}).click();
  await panel.getByRole('button',{name:branchName,exact:true}).click();
  await panel.getByLabel('كمية حركة الشحنة').fill('٢');
  const reference='shipment-browser-'+Date.now();
  await panel.getByLabel('مرجع حركة الشحنة أو سبب الفرق').fill(reference);
  let input,result;
  const path=u=>u.pathname.endsWith('/stock/shipments');
  await page.route(path,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   input=route.request().postDataJSON();
   const response=await route.fetch();assert.equal(response.status(),200);
   result=await response.json();await route.abort();
  });
  await panel.getByRole('button',{name:'مراجعة حركة الشحنة',exact:true}).click();
  await panel.getByRole('button',{name:'تأكيد حركة الشحنة',exact:true}).click();
  await panel.getByText('تعذر تأكيد الحركة. أعد التحقق من الطلب نفسه.',{exact:true}).waitFor();
  await page.unroute(path);
  await coverage.checkpoint(page);await page.reload();panel=await inspect();
  const retry=panel.getByRole('button',{name:'إعادة التحقق من حركة الشحنة',exact:true});
  await retry.waitFor();
  const response=page.waitForResponse(r=>path(new URL(r.url()))&&r.request().method()==='POST');
  await retry.click();
  const replay=await response;
  assert.deepEqual(replay.request().postDataJSON(),input);
  assert.deepEqual(await replay.json(),result);
  await panel.getByText(new RegExp(reference)).waitFor();
  const row=panel.getByText(new RegExp(reference)).locator('..');
  await row.getByRole('button',{name:'تسجيل وصول',exact:true}).click();
  await panel.getByLabel('كمية حركة الشحنة').fill('١');
  await panel.getByLabel('مرجع حركة الشحنة أو سبب الفرق').fill('وصول جزئي');
  await panel.getByRole('button',{name:'مراجعة حركة الشحنة',exact:true}).click();
  await panel.getByRole('button',{name:'تأكيد حركة الشحنة',exact:true}).click();
  await panel.getByText('وصل 1 · أُعيد 0 · فرق 0',{exact:true}).waitFor();
  await row.getByRole('button',{name:'سجل الشحنة',exact:true}).click();
  await row.getByText(/تسجيل وصول · 1 · وصول جزئي/).waitFor();
  const expiryPath=u=>u.pathname.endsWith('/expiry-review');
  await page.route(expiryPath,route=>route.fulfill({status:503}),{times:1});
  await row.getByRole('button',{name:'مراجعة صلاحية الشحنة',exact:true}).click();
  await panel.getByText('تعذر تحميل صلاحية دفعات الشحنة. أعد المحاولة.',{exact:true}).waitFor();
  await page.route(expiryPath,async route=>{
   const shipmentId=new URL(route.request().url()).pathname.split('/').at(-2);
   await route.fulfill({json:{shipmentId,lots:[{lotId:'11111111-1111-4111-8111-111111111111',
    code:'دفعة اختبار',unit:'قطعة',expiresOn:'2026-01-01',quantity:1}],next:null}});
  },{times:1});
  await row.getByRole('button',{name:'مراجعة صلاحية الشحنة',exact:true}).click();
  await row.getByText('دفعة اختبار · 2026-01-01 · 1 قطعة',{exact:true}).waitFor();
  console.log('PASS Merchant shipment recovery, partial arrival and expiry review');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error('Stock shipments browser:',e.message);process.exitCode=1});
