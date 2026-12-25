const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

let phase='startup';
(async()=>{
 const [merchantOrigin,operatorOrigin,owner,reviewer,subject,providerUrl,adminToken,wallet,ungranted]=JSON.parse(readFileSync(0,'utf8'));
 for(const origin of [merchantOrigin,operatorOrigin,providerUrl])
  assert.match(origin,/^http:\/\/(?:merchant\.localhost|operator\.localhost|127\.0\.0\.1):[0-9]+$/);
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 const login=async(page,[email,password])=>{
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
 };
 const merchant=async()=>{
  const context=await browser.newContext({viewport:{width:390,height:844}});
  const page=await context.newPage();
  await serveFixtureRole(page,merchantOrigin,'merchant',{gateway:true});
  await coverage.start(page,'merchant',merchantOrigin);
  await page.goto(merchantOrigin);await login(page,owner);
  await page.getByText('اختر متجراً',{exact:true}).waitFor();
  await page.getByRole('button',{name:'الحساب',exact:true}).click();
  await page.getByRole('button',{name:'طلب سحب المستحقات',exact:true}).click();
  await page.getByText('طلب سحب المستحقات التجريبية',{exact:true}).waitFor();
  await page.getByLabel('مبلغ السحب',{exact:true}).waitFor();
  return {context,page};
 };
 const request=async(page,amount)=>{
  await page.getByLabel('مبلغ السحب',{exact:true}).fill(amount);
  await page.getByRole('button',{name:'أؤكد طلب سحب المبلغ إلى المحفظة المعتمدة',exact:true}).click();
  await page.getByRole('button',{name:'إرسال طلب السحب',exact:true}).click();
 };
 try{
  phase='lost merchant response';
  const first=await merchant();
  let requestId;
  await first.page.route(url=>url.pathname==='/merchant/payouts',async route=>{
   if(route.request().method()!=='POST'){await route.continue();return;}
   const response=await route.fetch();assert.equal(response.status(),200);
   requestId=(await response.json()).requestId;await route.abort('failed');
  });
  await request(first.page,'3.00');
  await first.page.getByText('لم تتضح نتيجة الطلب. تحقق من الطلب المحفوظ قبل إرسال طلب آخر.',{exact:true}).waitFor();
  assert.ok(requestId);
  await first.page.getByRole('button',{name:'التحقق من طلب السحب نفسه',exact:true}).click();
  await first.page.getByText('بانتظار مراجعة المالية',{exact:true}).waitFor();
  await coverage.finish(first.page);await first.context.close();

  phase='cross-device readback';
  const recovered=await merchant();
  await recovered.page.getByText('بانتظار مراجعة المالية',{exact:true}).waitFor();
  await recovered.page.getByText(`المرجع ${requestId}`,{exact:true}).waitFor();
  const context=await browser.newContext({viewport:{width:1280,height:800}});
  const operator=await context.newPage();
  await serveFixtureRole(operator,operatorOrigin,'operator',{gateway:true});
  await coverage.start(operator,'operator',operatorOrigin);
  await operator.goto(operatorOrigin);await login(operator,reviewer);
  await openOperatorSection(operator,'سحب المستحقات');
  const row=operator.getByRole('region',{name:`طلب سحب ${requestId}`,exact:true});

  phase='approval with lost response';
  let approved=false;
  await operator.route(url=>url.pathname===`/operator/payouts/${requestId}/review`,async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);
   approved=true;await route.abort('failed');
  });
  await row.getByRole('button',{name:'مراجعة السحب',exact:true}).click();
  await row.getByLabel('سبب القرار',{exact:true}).fill('تمت مراجعة المبلغ والوجهة');
  await row.getByRole('checkbox',{name:'أؤكد مراجعة المبلغ والوجهة',exact:true}).check();
  await row.getByRole('button',{name:'تأكيد القرار',exact:true}).click();
  await operator.getByText('تم التحقق من النتيجة المسجلة. راجع الحالة المعروضة.',{exact:true}).waitFor();
  assert.ok(approved);

  phase='provider pending and confirmed';
  const pending=operator.waitForResponse(r=>new URL(r.url()).pathname===`/operator/payouts/${requestId}/reconcile`&&r.request().method()==='POST');
  await row.getByRole('button',{name:'إرسال ومطابقة التحويل',exact:true}).click();
  assert.equal((await pending).status(),200);
  await row.getByText('معتمد وبانتظار تأكيد المزود',{exact:true}).waitFor();
  const seeded=await fetch(`${providerUrl}/admin/payouts`,{method:'POST',
   headers:{Authorization:`Bearer ${adminToken}`,'Content-Type':'application/json'},
   body:JSON.stringify({provider:'synthetic-a',reference:requestId,walletReference:wallet,ownerSubject:subject,
    amountMinor:300,currency:'YER',status:'confirmed'})});
  assert.equal(seeded.status,200);
  const confirmed=operator.waitForResponse(r=>new URL(r.url()).pathname===`/operator/payouts/${requestId}/reconcile`&&r.request().method()==='POST');
  await row.getByRole('button',{name:'إرسال ومطابقة التحويل',exact:true}).click();
  assert.equal((await confirmed).status(),200);
  await row.getByText('تم التحويل',{exact:true}).waitFor();
  await recovered.page.getByRole('button',{name:'تحديث طلبات السحب',exact:true}).click();
  await recovered.page.getByText('تم تأكيد التحويل',{exact:true}).waitFor();

  phase='rejected request';
  const secondResponse=recovered.page.waitForResponse(r=>new URL(r.url()).pathname==='/merchant/payouts'&&r.request().method()==='POST');
  await request(recovered.page,'1.00');
  const secondId=(await (await secondResponse).json()).requestId;
  await recovered.page.getByText('بانتظار مراجعة المالية',{exact:true}).waitFor();
  // Refresh the authenticated workspace to discover the new request.
  await operator.getByRole('button',{name:'تحديث طلبات السحب',exact:true}).click();
  const pendingRow=operator.getByRole('region',{name:`طلب سحب ${secondId}`,exact:true});
  await pendingRow.getByRole('button',{name:'مراجعة السحب',exact:true}).click();
  await pendingRow.getByRole('radio',{name:'رفض',exact:true}).check();
  await pendingRow.getByLabel('سبب القرار',{exact:true}).fill('رفض اختبار الاسترجاع');
  await pendingRow.getByRole('button',{name:'تأكيد القرار',exact:true}).click();
  await pendingRow.getByText('مرفوض',{exact:true}).waitFor();
  await recovered.page.getByRole('button',{name:'تحديث طلبات السحب',exact:true}).click();
  await recovered.page.getByText('رُفض الطلب وأُعيد المبلغ إلى الرصيد المتاح',{exact:true}).waitFor();
  phase='cancel before delayed request reaches the server';
  let delayed,merchantScope;
  const intercept=async route=>{
   if(route.request().method()!=='POST'){await route.continue();return;}
   delayed=route.request().postDataJSON();
   merchantScope=(await route.request().allHeaders())['x-merchant-context'];
   await route.abort('failed');
  };
  await recovered.page.route(url=>url.pathname==='/merchant/payouts',intercept);
  await request(recovered.page,'1.00');
  await recovered.page.getByText('لم تتضح نتيجة الطلب. تحقق من الطلب المحفوظ قبل إرسال طلب آخر.',{exact:true}).waitFor();
  assert.ok(delayed?.requestId);
  phase='lost cancellation response';
  const cancelPath=`/merchant/payouts/${delayed.requestId}/cancel`;
  const loseCancel=async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);
   assert.equal((await response.json()).cancelled,true);
   await route.abort('failed');
  };
  await recovered.page.route(url=>url.pathname===cancelPath,loseCancel);
  await recovered.page.getByRole('button',{name:'إلغاء الطلب المحفوظ',exact:true}).click();
  await recovered.page.getByText('لم تتضح نتيجة الإلغاء. تحقق من الإلغاء بالمرجع نفسه قبل بدء طلب آخر.',{exact:true}).waitFor();
  await recovered.page.unrouteAll({behavior:'wait'});
  await recovered.page.getByRole('button',{name:'التحقق من إلغاء الطلب نفسه',exact:true}).click();
  await recovered.page.getByText('أُلغي الطلب المحفوظ. لن يُرسل هذا المرجع مرة أخرى.',{exact:true}).waitFor();
  const delayedStatus=await recovered.page.evaluate(async ({command,scope})=>{
   const response=await fetch('/merchant/payouts',{method:'POST',
    headers:{'Content-Type':'application/json',...(scope?{'X-Merchant-Context':scope}:{})},body:JSON.stringify(command)});
   return response.status;
  },{command:delayed,scope:merchantScope});
  assert.equal(delayedStatus,409);
  phase='Operator without Finance permission remains in workspace';
  const deniedContext=await browser.newContext({viewport:{width:1280,height:800}});
  const denied=await deniedContext.newPage();
  await serveFixtureRole(denied,operatorOrigin,'operator',{gateway:true});
  await coverage.start(denied,'operator',operatorOrigin);
  await denied.goto(operatorOrigin);await login(denied,ungranted);
  await openOperatorSection(denied,'سحب المستحقات');
  await denied.getByText('ليس لهذا الحساب إذن مراجعة طلبات السحب.',{exact:true}).waitFor();
  await denied.getByLabel('البحث في الأقسام والمتاجر والحملات وحالات الدعم',{exact:true}).waitFor();
  await coverage.finish(denied);await deniedContext.close();await coverage.finish(operator);await context.close();await coverage.finish(recovered.page);await recovered.context.close();
  console.log('PASS Merchant payout lost response, recovery, review, provider reconciliation and rejection');
 }finally{try{await coverage.finishAll();}finally{await browser.close();};}
})().catch(error=>{console.error('FAIL Merchant payout browser',phase,error);process.exitCode=1;});
