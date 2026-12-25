const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

let phase='startup';
(async()=>{
 const [captainOrigin,operatorOrigin,captain,reviewer,subject,providerUrl,adminToken,wallet]=JSON.parse(readFileSync(0,'utf8'));
 for(const origin of [captainOrigin,operatorOrigin,providerUrl])
  assert.match(origin,/^http:\/\/(?:captain\.localhost|operator\.localhost|127\.0\.0\.1):[0-9]+$/);
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 const login=async(page,[email,password])=>{
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
 };
 const openCaptain=async(context)=>{
  const ctx=context??await browser.newContext({viewport:{width:390,height:844}});
  const page=await ctx.newPage();
  await serveFixtureRole(page,captainOrigin,'captain',{gateway:true});
  await coverage.start(page,'captain',captainOrigin);
  await page.goto(captainOrigin);if(!context)await login(page,captain);
  await page.getByRole('button',{name:'المزيد',exact:true}).click();
  await page.getByRole('button',{name:'سحب الأرباح',exact:true}).click();
  await page.getByText('طلب سحب المستحقات التجريبية',{exact:true}).waitFor();
  return page;
 };
 const request=async(page,amount)=>{
  await page.getByLabel('مبلغ السحب',{exact:true}).fill(amount);
  await page.getByRole('button',{name:'أؤكد طلب سحب المبلغ إلى المحفظة المعتمدة',exact:true}).click();
  await page.getByRole('button',{name:'إرسال طلب السحب',exact:true}).click();
 };
 try{
  phase='lost request';
  const first=await openCaptain();
  let requestId,finish;
  const intercepted=new Promise(resolve=>{finish=resolve;});
  await first.route(url=>url.pathname==='/captain/payouts',async route=>{
   if(route.request().method()!=='POST'){await route.continue();return;}
   const response=await route.fetch();assert.equal(response.status(),200);
   requestId=(await response.json()).requestId;await route.abort('failed');finish();
  });
  await request(first,'1.00');
  await Promise.race([intercepted,new Promise((_,reject)=>setTimeout(()=>reject(new Error('Request not intercepted')),15000).unref())]);
  await first.getByRole('button',{name:'التحقق من طلب السحب نفسه',exact:true}).click();
  await first.getByText('بانتظار مراجعة المالية',{exact:true}).waitFor();
  assert.ok(requestId);await coverage.finish(first);await first.context().close();

  phase='cross-device and review';
  const recovered=await openCaptain();
  await recovered.getByText('بانتظار مراجعة المالية',{exact:true}).waitFor();
  const operatorContext=await browser.newContext({viewport:{width:1280,height:800}});
  const operator=await operatorContext.newPage();
  await serveFixtureRole(operator,operatorOrigin,'operator',{gateway:true});
  await coverage.start(operator,'operator',operatorOrigin);
  await operator.goto(operatorOrigin);await login(operator,reviewer);
  await openOperatorSection(operator,'سحب أرباح الكباتن');
  const row=operator.getByRole('region',{name:`طلب سحب ${requestId}`,exact:true});
  let reviewed,reviewDone;
  const reviewIntercepted=new Promise(resolve=>{reviewDone=resolve;});
  await operator.route(url=>url.pathname===`/operator/captain-payouts/${requestId}/review`,async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);
   reviewed=true;await route.abort('failed');reviewDone();
  });
  await row.getByRole('button',{name:'مراجعة السحب',exact:true}).click();
  await row.getByLabel('سبب القرار',{exact:true}).fill('تمت مراجعة المبلغ والوجهة');
  await row.getByRole('checkbox',{name:'أؤكد مراجعة المبلغ والوجهة',exact:true}).check();
  await row.getByRole('button',{name:'تأكيد القرار',exact:true}).click();
  await Promise.race([reviewIntercepted,new Promise((_,reject)=>setTimeout(()=>reject(new Error('Review not intercepted')),15000).unref())]);
  await operator.getByText('تم التحقق من النتيجة المسجلة. راجع الحالة المعروضة.',{exact:true}).waitFor();
  assert.ok(reviewed);
  phase='provider pending and confirmed';
  const pending=operator.waitForResponse(r=>new URL(r.url()).pathname===`/operator/captain-payouts/${requestId}/reconcile`&&r.request().method()==='POST');
  await row.getByRole('button',{name:'إرسال ومطابقة التحويل',exact:true}).click();
  assert.equal((await pending).status(),200);
  await row.getByText('معتمد وبانتظار تأكيد المزود',{exact:true}).waitFor();
  const seeded=await fetch(providerUrl+'/admin/payouts',{method:'POST',
   headers:{Authorization:`Bearer ${adminToken}`,'Content-Type':'application/json'},
   body:JSON.stringify({provider:'synthetic-a',reference:requestId,walletReference:wallet,ownerSubject:subject,
     amountMinor:100,currency:'YER',status:'confirmed'})});
  assert.equal(seeded.status,200);
  const confirmed=operator.waitForResponse(r=>new URL(r.url()).pathname===`/operator/captain-payouts/${requestId}/reconcile`&&r.request().method()==='POST');
  await row.getByRole('button',{name:'إرسال ومطابقة التحويل',exact:true}).click();
  assert.equal((await confirmed).status(),200);
  await row.getByText('تم التحويل',{exact:true}).waitFor();
  await recovered.getByRole('button',{name:'تحديث طلبات السحب',exact:true}).click();
  await recovered.getByText('تم تأكيد التحويل',{exact:true}).waitFor();

  phase='cancel delayed request';
  let delayed,delayedDone;
  const delayedIntercepted=new Promise(resolve=>{delayedDone=resolve;});
  await recovered.route(url=>url.pathname==='/captain/payouts',async route=>{
   if(route.request().method()!=='POST'){await route.continue();return;}
   delayed=route.request().postDataJSON();await route.abort('failed');delayedDone();
  });
  await request(recovered,'1.00');
  await Promise.race([delayedIntercepted,new Promise((_,reject)=>setTimeout(()=>reject(new Error('Delayed request not intercepted')),15000).unref())]);
  let cancelDone;
  const cancelIntercepted=new Promise(resolve=>{cancelDone=resolve;});
  const cancelMatch=url=>url.pathname===`/captain/payouts/${delayed.requestId}/cancel`;
  await recovered.route(cancelMatch,async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);
   assert.equal((await response.json()).cancelled,true);
   await route.abort('failed');cancelDone();
  });
  await recovered.getByRole('button',{name:'إلغاء الطلب المحفوظ',exact:true}).click();
  await Promise.race([cancelIntercepted,new Promise((_,reject)=>setTimeout(()=>reject(new Error('Cancellation not intercepted')),15000).unref())]);
  await recovered.unroute(cancelMatch);
  await recovered.getByRole('button',{name:'التحقق من إلغاء الطلب نفسه',exact:true}).click();
  await recovered.getByText('أُلغي الطلب المحفوظ. لن يُرسل هذا المرجع مرة أخرى.',{exact:true}).waitFor();
  await recovered.unrouteAll({behavior:'wait'});
  phase='independent tabs';
  const tabA=await openCaptain(),tabB=await openCaptain(tabA.context());
  const lose=async(page,amount)=>{
   let command,done;
   const intercepted=new Promise(resolve=>{done=resolve;});
   await page.route(url=>url.pathname==='/captain/payouts',async route=>{
    if(route.request().method()!=='POST'){await route.continue();return;}
    command=route.request().postDataJSON();await route.abort('failed');done();
   });
   await request(page,amount);
   await Promise.race([intercepted,new Promise((_,reject)=>setTimeout(()=>reject(new Error('Tab request not intercepted')),15000).unref())]);
   await page.getByRole('button',{name:'التحقق من طلب السحب نفسه',exact:true}).waitFor();
   return command;
  };
  const a=await lose(tabA,'0.10');
  const b=await lose(tabB,'0.20');
  assert.notEqual(a.requestId,b.requestId);
  await coverage.checkpoint(tabA);await tabA.reload();
  await tabA.getByText('طلب محفوظ للتحقق · '+a.requestId,{exact:true}).waitFor();
  await tabB.getByText('طلب محفوظ للتحقق · '+b.requestId,{exact:true}).waitFor();
  await tabA.unrouteAll({behavior:'wait'});
  const accepted=tabA.waitForResponse(r=>new URL(r.url()).pathname==='/captain/payouts'&&r.request().method()==='POST');
  await tabA.getByRole('button',{name:'التحقق من طلب السحب نفسه',exact:true}).click();
  assert.equal((await accepted).status(),200);
  await tabA.getByText('بانتظار مراجعة المالية',{exact:true}).waitFor();
  await tabB.getByText('طلب محفوظ للتحقق · '+b.requestId,{exact:true}).waitFor();
  await tabB.getByRole('button',{name:'إلغاء الطلب المحفوظ',exact:true}).click();
  await tabB.getByText('أُلغي الطلب المحفوظ. لن يُرسل هذا المرجع مرة أخرى.',{exact:true}).waitFor();
  await tabB.unrouteAll({behavior:'wait'});
  const secondRequest=tabB.waitForResponse(r=>new URL(r.url()).pathname==='/captain/payouts'&&r.request().method()==='POST');
  await request(tabB,'0.20');
  const secondResponse=await secondRequest;
  assert.equal(secondResponse.status(),200);
  const secondId=(await secondResponse.json()).requestId;
  await operator.getByRole('button',{name:'تحديث طلبات السحب',exact:true}).click();
  const tabRow=operator.getByRole('region',{name:`طلب سحب ${a.requestId}`,exact:true});
  let lostReviewDone;
  const lostReview=new Promise(resolve=>{lostReviewDone=resolve;});
  await operator.route(url=>url.pathname===`/operator/captain-payouts/${a.requestId}/review`,async route=>{
   await route.abort('failed');lostReviewDone();
  });
  await tabRow.getByRole('button',{name:'مراجعة السحب',exact:true}).click();
  await tabRow.getByRole('radio',{name:'رفض',exact:true}).check();
  await tabRow.getByLabel('سبب القرار',{exact:true}).fill('رفض اختبار الاسترجاع');
  await tabRow.getByRole('button',{name:'تأكيد القرار',exact:true}).click();
  await Promise.race([lostReview,new Promise((_,reject)=>setTimeout(()=>reject(new Error('Review not intercepted')),15000).unref())]);
  await operator.getByText('إجراء محفوظ للتحقق · '+a.requestId,{exact:true}).waitFor();
  const otherOperator=await operator.context().newPage();
  await serveFixtureRole(otherOperator,operatorOrigin,'operator',{gateway:true});
  await coverage.start(otherOperator,'operator',operatorOrigin);
  await otherOperator.goto(operatorOrigin);
  await openOperatorSection(otherOperator,'سحب أرباح الكباتن');
  const otherRow=otherOperator.getByRole('region',{name:`طلب سحب ${secondId}`,exact:true});
  await otherRow.getByRole('button',{name:'مراجعة السحب',exact:true}).click();
  await otherRow.getByRole('radio',{name:'رفض',exact:true}).check();
  await otherRow.getByLabel('سبب القرار',{exact:true}).fill('رفض طلب مستقل');
  await otherRow.getByRole('button',{name:'تأكيد القرار',exact:true}).click();
  await otherRow.getByText('مرفوض',{exact:true}).waitFor();
  await coverage.checkpoint(operator);await operator.reload();
  await operator.getByText('إجراء محفوظ للتحقق · '+a.requestId,{exact:true}).waitFor();
  await operator.unrouteAll({behavior:'wait'});
  await operator.getByRole('button',{name:'إعادة الإجراء نفسه',exact:true}).click();
  await tabRow.getByText('مرفوض',{exact:true}).waitFor();
  await coverage.finish(tabA);await coverage.finish(tabB);await tabA.context().close();
  console.log('PASS Captain payout lost response, review, provider reconciliation and cancellation');
 }finally{try{await coverage.finishAll();}finally{await browser.close();};}
})().catch(error=>{console.error('FAIL Captain payout browser',phase,error.message);process.exitCode=1;});
