const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');

let phase='startup';
(async()=>{
 const [origin,qualified,review]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/customer\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  phase='bundle freshness';
  await serveFixtureRole(page,origin,'customer',{gateway:true});
  await coverage.start(page,'customer',origin);
  phase='qualified account';
  await page.goto(origin+'/?account=1');
  const login=async ([email,password])=>{
   await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
   await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
   await page.getByText('دخول',{exact:true}).click();
  };
  await login(qualified);
  phase='qualified orders navigation';
  await page.getByText('طلباتي',{exact:true}).click();
  phase='qualified progress';
  await page.getByText('الطلبات المكتملة التي تم التحقق من دفعها 3 من 3',{exact:true}).waitFor();
  await page.getByText('اكتمل عدد الطلبات المطلوب للتأهل للطلبات المعتادة.',{exact:true}).waitFor();
  assert.equal(await page.getByText('تحتاج أدلة بعض الطلبات المكتملة إلى مراجعة.',{exact:true}).count(),0);
  phase='account navigation for logout';
  await page.goto(origin+'/?account=1');
  await page.getByText('تسجيل الخروج',{exact:true}).click();
  phase='review account';
  await login(review);
  phase='review orders navigation';
  await page.getByText('طلباتي',{exact:true}).click();
  phase='review progress';
  await page.getByText('الطلبات المكتملة التي تم التحقق من دفعها 0 من 3',{exact:true}).waitFor();
  await page.getByText('تحتاج أدلة بعض الطلبات المكتملة إلى مراجعة.',{exact:true}).waitFor();
  assert.equal(await page.getByText('اكتمل عدد الطلبات المطلوب للتأهل للطلبات المعتادة.',{exact:true}).count(),0);
  console.log('PASS Customer qualification progress, review and account switching');
  await coverage.finish(page);await page.close();
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
})().catch(error=>{console.error('FAIL Customer qualification browser',phase,error.name);process.exitCode=1});
