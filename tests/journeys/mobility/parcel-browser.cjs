const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');

async function verify(){
 const [origin,customer,operator,area]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 const open=async(role,credentials,route)=>{
  const page=await browser.newPage({viewport:{width:role==='operator'?1280:390,height:850}});
  await serveFixtureRole(page,origin,role);
  await coverage.start(page,role,origin);
  await page.goto(origin+route);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  return page;
 };
 try {
  const buyer=await open('customer',customer,'/?account=1');
  await buyer.getByRole('button',{name:'خدمة الطرود',exact:true}).click();
  const endpoint='/logistics/parcels';
  await buyer.getByRole('button',{name:'إرسال طلب الطرد',exact:true}).click();
  await buyer.getByText('يرجى تعبئة جميع بيانات الاستلام والتسليم ووصف الطرد.',{exact:true}).waitFor();
  const created=buyer.waitForResponse(r=>new URL(r.url()).pathname===endpoint&&r.request().method()==='POST');
  const areas=buyer.getByRole('button',{name:area,exact:true});
  await areas.nth(0).click();
  await areas.nth(1).click();
  for(const [label,value] of [['عنوان الاستلام','شارع استلام اختبار'],['عنوان التسليم','شارع تسليم اختبار'],
   ['اسم المستلم','مستلم تجريبي'],['وصف الطرد','طرد واجهة اختبار']]) await buyer.getByLabel(label,{exact:true}).fill(value);
  await buyer.getByRole('button',{name:'إرسال طلب الطرد',exact:true}).click();
  const response=await created;
  assert.equal(response.status(),201);
  const {id}=await response.json();
  const op=await open('operator',operator,'/#/logistics');
  const row=op.getByRole('row').filter({has:op.getByText('طرد واجهة اختبار',{exact:true})});
  await row.getByRole('button',{name:'تسعير / تحديث',exact:true}).click();
  const dialog=op.getByRole('dialog');
  await dialog.getByRole('button',{name:'حفظ التحديث',exact:true}).click();
  await op.getByText('أدخل قيمة عرض سعر صالحة.',{exact:true}).waitFor();
  await dialog.getByPlaceholder('قيمة عرض السعر بالوحدة الصغرى (إلزامي عند التسعير)').fill('١٧٥٠');
  await dialog.getByPlaceholder('ملاحظة تشغيلية للعميل').fill('تسعير تجريبي');
  const quote=op.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/'+id+'/status')&&r.request().method()==='POST');
  await dialog.getByRole('button',{name:'حفظ التحديث',exact:true}).click();
  assert.equal((await quote).status(),200);
  await row.getByText('تم التسعير',{exact:true}).waitFor();
  const stale=buyer.waitForResponse(r=>new URL(r.url()).pathname===endpoint+'/'+id+'/cancel'&&r.request().method()==='POST');
  const card=buyer.getByTestId('customer-parcels-panel');
  await card.getByRole('button',{name:'إلغاء الطلب',exact:true}).click();
  assert.equal((await stale).status(),409);
  await buyer.getByText('تغيّرت حالة الطلب. تم تحديث القائمة.',{exact:true}).waitFor({timeout:5000});
  await buyer.getByText('عرض السعر: 17.50 YER',{exact:true}).waitFor();
  await buyer.getByText('ملاحظة: تسعير تجريبي',{exact:true}).waitFor();
  await row.getByRole('button',{name:'تسعير / تحديث',exact:true}).click();
  const cancelled=buyer.waitForResponse(r=>new URL(r.url()).pathname===endpoint+'/'+id+'/cancel'&&r.request().method()==='POST');
  await card.getByRole('button',{name:'إلغاء الطلب',exact:true}).click();
  assert.equal((await cancelled).status(),200);
  await buyer.getByText('تم إلغاء طلب الطرد #'+id+'.',{exact:true}).waitFor();
  const staleUpdate=op.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/'+id+'/status')&&r.request().method()==='POST');
  await dialog.getByRole('button',{name:'حفظ التحديث',exact:true}).click();
  assert.equal((await staleUpdate).status(),409);
  await op.getByText('تغيّرت بيانات الطرد. تم تحديث القائمة.',{exact:true}).waitFor();
  await dialog.waitFor({state:'hidden'});
  await row.getByText('ملغي',{exact:true}).waitFor();
  assert.ok(await row.getByRole('button',{name:'تسعير / تحديث',exact:true}).isDisabled());
  console.log('PASS Parcel browser request, quote validation and Customer cancellation verified by Operator readback');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(error=>{console.error(error.message);process.exitCode=1;});
