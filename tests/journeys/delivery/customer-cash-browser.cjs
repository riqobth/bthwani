const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');

(async()=>{
 const [origin,[email,password],storeId,itemId,freeItemId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 let page;
 try{
  page=await browser.newPage({viewport:{width:390,height:844}});
  await serveFixtureRole(page,origin,'customer');
  await coverage.start(page,'customer',origin);
  await page.goto(origin+'/?account=1');
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
  await coverage.checkpoint(page);await page.goto(origin+'/store/'+storeId);
  const availability=u=>u.pathname===`/public/stores/${storeId}/checkout-payment-readiness`;
  await page.route(availability,route=>route.fulfill({status:404,json:{error:'unavailable'}}),{times:1});
  await page.getByTestId('market-offer-'+itemId).getByRole('button',{name:/^إضافة /}).click();
  await page.getByText('تعذّر التحقق من طريقة الدفع. احتفظنا بسلتك وعنوانك.',{exact:true}).waitFor();
  const confirm=page.getByRole('button',{name:'تأكيد الطلب',exact:true});
  assert.ok(await confirm.isDisabled());
  await page.getByRole('button',{name:'إعادة التحقق',exact:true}).click();
  await page.getByRole('button',{name:'كابتن بثواني',exact:true}).click();
  const cash=page.getByRole('button',{name:'الدفع نقدًا عند الاستلام',exact:true});
  await cash.waitFor();
  await page.getByLabel('اسم المستلم',{exact:true}).fill('مستلم اختبار');
  await page.getByLabel('عنوان التوصيل',{exact:true}).fill('شارع الاختبار');
  assert.ok(await confirm.isDisabled());
  await cash.click();
  await require('../_shared/visual-baseline.cjs').assertVisualBaseline(
   page.getByTestId('checkout-payment-choice'),path.join(__dirname,'customer-cash-choice.png'));
  await page.getByRole('button',{name:'أؤكد تفاصيل الطلب النقدي',exact:true}).waitFor();
  assert.ok(await confirm.isDisabled());
  await page.getByRole('button',{name:'أؤكد تفاصيل الطلب النقدي',exact:true}).click();
  await page.getByRole('button',{name:'تحديد دبوس التوصيل اختياريًا',exact:true}).click();
  await page.getByLabel('خط عرض التوصيل',{exact:true}).fill('15');
  await page.getByLabel('خط طول التوصيل',{exact:true}).fill('44');
  // Supply a synthetic location. No device location is read.
  await page.evaluate(()=>{
   window.locationTestResult='far';
   Object.defineProperty(navigator,'geolocation',{configurable:true,value:{
    getCurrentPosition(success,error){
     if(window.locationTestResult==='denied'){error({code:1});return;}
     success({coords:{latitude:15.02,longitude:44,accuracy:20}});
    }
   }});
  });
  const compare=page.getByRole('button',{name:'مقارنة العنوان بموقعي',exact:true});
  await compare.click();
  const mismatch=page.getByText(/موقعك مختلف عن عنوان التوصيل/);
  await mismatch.waitFor();
  assert.ok(await confirm.isDisabled(),'a distant selected destination needs an explicit review');
  await page.evaluate(()=>{window.locationTestResult='denied'});
  await compare.click();
  await page.getByText('لم يُسمح باستخدام الموقع. يمكنك إعادة المحاولة.',{exact:true}).waitFor();
  await mismatch.waitFor();
  assert.ok(await confirm.isDisabled(),'a failed retry must not clear the existing review');
  await page.getByRole('button',{name:'متابعة بالعنوان المحدد',exact:true}).click();
  // Adding the destination pin also invalidates the earlier cash consent.
  await cash.click();
  await page.getByRole('button',{name:'أؤكد تفاصيل الطلب النقدي',exact:true}).click();
  assert.ok(await confirm.isEnabled(),'delivery to another recipient can be confirmed');
  await page.getByLabel('عنوان التوصيل',{exact:true}).fill('شارع آخر');
  await page.getByTestId('checkout-location-check').waitFor({state:'hidden'});
  assert.ok(await confirm.isDisabled());
  await page.getByTestId('checkout-cash-confirmation').waitFor({state:'hidden'});
  await page.getByLabel('عنوان التوصيل',{exact:true}).fill('شارع الاختبار');
  await cash.click();
  await page.getByRole('button',{name:'أؤكد تفاصيل الطلب النقدي',exact:true}).click();
  assert.ok(await confirm.isEnabled());
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
  const result=page.waitForResponse(r=>new URL(r.url()).pathname==='/orders'&&r.request().method()==='POST');
  await confirm.click();
  const response=await result;
  assert.equal(response.status(),200);
  assert.equal(response.request().postDataJSON().paymentMode,'cash');
  assert.equal(response.request().postDataJSON().riskConfirmed,true);
  const order=await response.json();
  assert.equal(order.paymentStatus,'cash_due');
  await page.getByRole('button',{name:`عرض إيصال الطلب رقم ${order.id}`,exact:true}).click();
  const receipt=page.getByTestId('customer-order-receipt');
  await receipt.getByText('الدفع نقدًا للكابتن عند الاستلام',{exact:true}).waitFor();
  assert.equal(await receipt.getByRole('button',{name:'الدفع بالمحفظة',exact:true}).count(),0);
  await coverage.checkpoint(page);await page.goto(origin+'/store/'+storeId);
  await page.getByTestId('market-offer-'+freeItemId).getByRole('button',{name:/^إضافة /}).click();
  const gap=page.getByText('ترتيب الدفع لهذا المتجر غير متاح حاليًا بهذه العملة. احتفظنا بسلتك وعنوانك.',{exact:true});
  await gap.waitFor();
  assert.ok(await page.getByRole('button',{name:'تأكيد الطلب',exact:true}).isDisabled());
  const retry=page.waitForResponse(r=>availability(new URL(r.url()))&&r.status()===200);
  await page.getByRole('button',{name:'إعادة التحقق',exact:true}).click();
  assert.equal((await (await retry).json()).state,'agreement_gap');
  await gap.waitFor();
  await page.getByTestId('cart-line-'+freeItemId).waitFor();
  assert.ok(await page.getByRole('button',{name:'تأكيد الطلب',exact:true}).isDisabled());
  console.log('PASS Customer cash selection, retry, submission and receipt');
 }catch(e){if(page)console.error('Customer screen:',(await page.locator('body').innerText()).slice(-4000));throw e}finally{try{await coverage.finishAll()}finally{await browser.close()}}
})().catch(e=>{console.error(e.message);process.exitCode=1});
