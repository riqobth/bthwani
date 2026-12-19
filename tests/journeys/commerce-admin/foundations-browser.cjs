const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');

async function verify(){
 const [origin,merchant,customer,operator,storeId,itemId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 const open=async(role,credentials,route)=>{
  const page=await browser.newPage({viewport:{width:role==='merchant'||role==='operator'?1280:390,height:850}});
  await serveFixtureRole(page,origin,role);
  await coverage.start(page,role,origin);
  await page.goto(origin+route);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  return page;
 };
 try{
  const seller=await open('merchant',merchant,'/');
  const click=(page,name)=>page.getByRole('button',{name,exact:true}).click();
  await click(seller,'العروض والكوبونات');
  await seller.getByLabel('رمز الكوبون',{exact:true}).fill('BROWSER10');
  await seller.getByLabel('عنوان العرض',{exact:true}).fill('خصم واجهة تجريبي');
  await seller.getByLabel('نسبة الخصم (%)',{exact:true}).fill('١٠');
  await click(seller,'إنشاء الكوبون');
  await seller.getByText('تم إنشاء الكوبون BROWSER10 بنجاح.',{exact:true}).waitFor();

  const buyer=await open('customer',customer,'/?account=1');
  await buyer.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
  let orderWrites=0;
  await buyer.route('**/orders',route=>route.request().method()==='POST'?(orderWrites++,route.abort()):route.continue());
  await coverage.finish(buyer);
  await coverage.start(buyer,'customer',origin);
  await buyer.goto(origin+'/store/'+storeId);
  await buyer.getByTestId('market-offer-'+itemId).getByRole('button',{name:/^إضافة /}).click();
  await buyer.getByLabel('رمز الكوبون',{exact:true}).fill('BROWSER10');
  await click(buyer,'تحقق من الكوبون');
  await buyer.getByText('كوبون صالح: خصم واجهة تجريبي',{exact:true}).waitFor();
  await buyer.getByText(/معاينة فقط ولا يُخصم تلقائيًا/).waitFor();
  assert.equal(orderWrites,0);

  await click(seller,'الموظفون');
  await seller.getByLabel('رقم الشخص (الموظف)',{exact:true}).fill('٢');
  await click(seller,'حفظ صلاحية الموظف');
  await seller.getByText(/تم حفظ صلاحية «.+» للموظف #2\./).waitFor();
  await click(seller,'سحب الصلاحية');
  await click(seller,'إلغاء');
  await seller.getByRole('button',{name:'سحب الصلاحية',exact:true}).waitFor();
  await click(seller,'سحب الصلاحية');
  await click(seller,'تأكيد السحب');
  await seller.getByText('تم سحب صلاحية الموظف #2.',{exact:true}).waitFor();
  await seller.getByText('مسحوبة',{exact:true}).waitFor();
  console.log('PASS Merchant coupon creation, Customer read-only discount and staff grant/revocation');
  const captain=await open('captain',operator,'/?page=vehicle');
  await captain.getByText('بانتظار مراجعة المشغل',{exact:true}).waitFor();
  await captain.getByLabel('رقم اللوحة',{exact:true}).fill('FLEET77');
  await click(captain,'تحديث بيانات المركبة');
  await captain.getByText('تم حفظ بيانات المركبة وإرسالها للمراجعة.',{exact:true}).waitFor();
  const review=await open('operator',operator,'/#/fleet');
  const vehicle=review.getByRole('row').filter({has:review.getByText(/FLEET77/)});
  await vehicle.getByRole('button',{name:'رفض',exact:true}).click();
  const dialog=review.getByRole('dialog');
  await dialog.getByPlaceholder('اذكر سبب رفض المركبة بوضوح').fill('اللوحة تحتاج مراجعة');
  await dialog.getByRole('button',{name:'تأكيد الرفض',exact:true}).click();
  await vehicle.getByText('مرفوضة',{exact:true}).waitFor();
  await click(captain,'تحديث الحالة');
  await captain.getByText('ملاحظة المشغل: اللوحة تحتاج مراجعة',{exact:true}).waitFor();
  await captain.getByLabel('اللون',{exact:true}).fill('رمادي');
  await click(captain,'تحديث بيانات المركبة');
  await captain.getByText('بانتظار مراجعة المشغل',{exact:true}).waitFor();
  await click(review,'تحديث الأسطول');
  await vehicle.getByText('بانتظار المراجعة',{exact:true}).waitFor();
  await vehicle.getByRole('button').filter({hasText:/توثيق/}).click();
  await vehicle.getByText('موثقة',{exact:true}).waitFor();
  await click(captain,'تحديث الحالة');
  await captain.getByText('موثقة',{exact:true}).waitFor();
  console.log('PASS Captain vehicle revision resets rejection and Operator verification reaches the owner');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(error=>{console.error(error.message);process.exitCode=1;});
