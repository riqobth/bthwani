const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
(async()=>{
 const [url,email,password,id,storeId,operatorCreds]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const coverage=new BrowserCoverage();
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage();
  await serveFixtureRole(page,url,'customer');
  await page.goto(url+'/?account=1');
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
  await coverage.start(page,'customer',url);
  await page.goto(url+'/?order='+id);
  await page.getByText('4 من 5',{exact:true}).click();
  await page.getByText('مراجعة التقييم',{exact:true}).click();
  let key,calls=0;
  await page.route('**/me/order-store-ratings/'+id,async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   calls++;assert.equal(route.request().postDataJSON().score,4);
   if(calls===1){assert.equal((await route.fetch()).status(),200);return route.abort();}
   return route.continue();
  });
  await page.getByText('تأكيد التقييم',{exact:true}).click();
  await page.getByText('لم يتأكد الحفظ. أعد محاولة التقييم نفسه.',{exact:true}).waitFor();
  await page.getByText('إعادة محاولة التقييم',{exact:true}).click();
  await page.getByText('تقييمك المسجّل 4 من 5',{exact:true}).waitFor();
  assert.equal(calls,2);
  await page.getByLabel('نص المراجعة',{exact:true}).fill('تجربة متجر جيدة');
  await page.getByText('مراجعة النص قبل الإرسال',{exact:true}).click();
  let reviewCalls=0;
  await page.route('**/me/store-reviews/'+id,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   reviewCalls++;
   if(reviewCalls===1){assert.equal((await route.fetch()).status(),200);return route.abort();}
   return route.continue();
  });
  await page.getByText('تأكيد إرسال المراجعة',{exact:true}).click();
  await page.getByText('لم يتأكد الإرسال. أعد محاولة المراجعة نفسها.',{exact:true}).waitFor();
  await page.getByText('إعادة محاولة المراجعة',{exact:true}).click();
  await page.getByText('بانتظار مراجعة المشغل',{exact:true}).waitFor();
  assert.equal(reviewCalls,2);
  assert.deepEqual((await (await page.request.get(url+'/public/stores/'+storeId+'/reviews')).json()).items,[]);
  const op=await browser.newPage();
  await coverage.start(op,'operator',url);
  await serveFixtureRole(op,url,'operator');
  await op.goto(url);
  await op.getByLabel('البريد الإلكتروني').fill(operatorCreds[0]);
  await op.getByLabel('كلمة المرور').fill(operatorCreds[1]);
  await op.getByRole('button',{name:'دخول'}).click();
  await openOperatorSection(op,'تقييمات المتاجر');
  const card=op.locator('.ant-card').filter({hasText:'تجربة متجر جيدة'}).last();
  if(process.env.BTHWANI_REVIEW_SCREENSHOT)await card.screenshot({path:process.env.BTHWANI_REVIEW_SCREENSHOT});
  await card.getByLabel('سبب القرار الداخلي',{exact:true}).fill('مراجعة موثقة');
  let decisions=0;
  await op.route('**/operator/store-reviews/*/decision',async route=>{
   decisions++;
   if(decisions===1){assert.equal((await route.fetch()).status(),200);return route.abort();}
   return route.continue();
  });
  await card.getByText('نشر المراجعة',{exact:true}).click();
  await card.getByText('لم يتأكد القرار. أعد محاولة القرار نفسه.',{exact:true}).waitFor();
  await card.getByText('إعادة محاولة القرار',{exact:true}).click();
  await card.waitFor({state:'detached'});
  assert.equal(decisions,2);
  await coverage.finish(page);
  await coverage.start(page,'customer',url);
  await page.reload();
  await page.getByText('نُشرت المراجعة',{exact:true}).waitFor();

  await coverage.finish(page);
  await coverage.start(page,'customer',url);
  await page.goto(url+'/store/'+storeId);
  await page.getByRole('button',{name:/تقييم المتجر 4\.00 من 5/}).waitFor();
  await page.getByRole('button',{name:/عرض توزيع التقييمات/}).click();
  await page.getByText('تقييمات العملاء',{exact:true}).waitFor();
  await page.getByText('إجمالي التقييمات (1)',{exact:true}).waitFor();
  await page.keyboard.press('Escape');
  await page.getByText('تقييمات العملاء',{exact:true}).waitFor({state:'hidden'});
  await page.getByRole('button',{name:/عرض توزيع التقييمات/}).click();
  await page.getByText('مراجعات المتجر',{exact:true}).click();
  await page.getByText('تجربة متجر جيدة',{exact:true}).waitFor();
  console.log('PASS authenticated Store rating, review moderation, lost responses and public summary');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
})().catch(e=>{console.error(e.message);process.exitCode=1});
