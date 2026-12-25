const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {randomUUID} = require('node:crypto');
const {launchBrowser} = require('../_shared/browser-launch.cjs');
const {serveFixtureRole} = require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection} = require('../_shared/operator-navigation.cjs');

let phase='startup';
(async()=>{
 const [merchantOrigin,operatorOrigin,owner,reviewer,subject,providerUrl,adminToken]=JSON.parse(readFileSync(0,'utf8'));
 for(const origin of [merchantOrigin,operatorOrigin,providerUrl])
  assert.match(origin,/^http:\/\/(?:merchant\.localhost|operator\.localhost|127\.0\.0\.1):[0-9]+$/);
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 const wallet='55555555-5555-4555-8555-555555555555';
 const rejectedWallet='66666666-6666-4666-8666-666666666666';
 try{
  const merchant=async()=>{
   const context=await browser.newContext({viewport:{width:390,height:844}});
   const page=await context.newPage();
   await serveFixtureRole(page,merchantOrigin,'merchant',{gateway:true});
   await coverage.start(page,'merchant',merchantOrigin);
   await page.goto(merchantOrigin);
   await login(page,owner);
   // Account ownership is available before any Store is selected.
   await page.getByText('اختر متجراً',{exact:true}).waitFor();
   await page.getByRole('button',{name:'الحساب',exact:true}).click();
   await page.getByRole('button',{name:'تغيير محفظة التاجر',exact:true}).click();
   await page.getByText('طلب تغيير محفظة الدفع التجريبية',{exact:true}).waitFor();
   return {context,page};
  };
  const login=async(page,[email,password])=>{
   await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
   await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
  };
  const request=async(page,ref)=>{
   await page.getByLabel('مرجع المحفظة الجديدة',{exact:true}).fill(ref);
   await page.getByRole('button',{name:'أؤكد طلب مراجعة هذه المحفظة',exact:true}).click();
   await page.getByRole('button',{name:'إرسال طلب المراجعة',exact:true}).click();
  };
  phase='merchant unknown submission';
  const first=await merchant();
  let requestId;
  let committed=false;
  await first.page.route(url=>url.pathname==='/merchant/wallet-changes',async route=>{
   if(route.request().method()!=='POST'){await route.continue();return;}
   const response=await route.fetch();
   assert.equal(response.status(),200);
   requestId=(await response.json()).requestId;
   committed=true;
   await route.abort('failed');
  });
  await request(first.page,wallet);
  await first.page.getByText('لم تتضح نتيجة الطلب. تحقق من الطلب نفسه قبل إعادة المحاولة.',{exact:true}).waitFor();
  assert.ok(committed&&requestId);
  await coverage.finish(first.page);await first.context.close();

  phase='cross-device recovery';
  const recovered=await merchant();
  await recovered.page.getByText('بانتظار تحقق فريق المالية',{exact:true}).waitFor();
  await recovered.page.getByText(`مرجع الطلب ${requestId}`,{exact:true}).waitFor();
  await recovered.page.getByText(`مرجع المحفظة ${wallet}`,{exact:true}).waitFor();

  phase='reviewer approval with lost response';
  const context=await browser.newContext({viewport:{width:1280,height:800}});
  const operator=await context.newPage();
  await serveFixtureRole(operator,operatorOrigin,'operator',{gateway:true});
  await coverage.start(operator,'operator',operatorOrigin);
  await operator.goto(operatorOrigin);
  await login(operator,reviewer);
  await openOperatorSection(operator,'مراجعة تغيير محافظ التجار');
  const row=operator.getByRole('region',{name:`طلب تغيير ${requestId}`,exact:true});
  await row.getByRole('button',{name:'مراجعة الطلب',exact:true}).waitFor();
  phase='definitive missing proof and safe discard';
  await row.getByRole('button',{name:'مراجعة الطلب',exact:true}).click();
  await row.getByLabel('سبب القرار',{exact:true}).fill('تم التحقق من ملكية المحفظة');
  await row.getByRole('checkbox',{name:'تحققت من ملكية التاجر للمحفظة لدى المزود'}).check();
  const rejectedResponse=operator.waitForResponse(r=>
   new URL(r.url()).pathname===`/operator/merchant-wallet-changes/${requestId}/review`&&r.request().method()==='POST');
  await row.getByRole('button',{name:'تأكيد القرار',exact:true}).click();
  assert.equal((await rejectedResponse).status(),409);
  await operator.getByRole('button',{name:'ترك القرار المحفوظ ومراجعة الطلب',exact:true}).click();
  await row.getByRole('button',{name:'مراجعة الطلب',exact:true}).waitFor();
  const proof={requestId,provider:'synthetic-a',walletReference:wallet,ownerSubject:subject,
   proofId:randomUUID(),status:'verified',expiresAt:new Date(Date.now()+300000).toISOString()};
  const seeded=await fetch(`${providerUrl}/admin/ownership`,{method:'POST',
   headers:{Authorization:`Bearer ${adminToken}`,'Content-Type':'application/json'},body:JSON.stringify(proof)});
  assert.equal(seeded.status,200);
  let reviewed=false;
  await operator.route(url=>url.pathname===`/operator/merchant-wallet-changes/${requestId}/review`,async route=>{
   const response=await route.fetch();
   assert.equal(response.status(),200);
   reviewed=true;
   await route.abort('failed');
  });
  await row.getByRole('button',{name:'مراجعة الطلب',exact:true}).click();
  await row.getByLabel('سبب القرار',{exact:true}).fill('تم التحقق من ملكية المحفظة');
  await row.getByRole('checkbox',{name:'تحققت من ملكية التاجر للمحفظة لدى المزود'}).check();
  await row.getByRole('button',{name:'تأكيد القرار',exact:true}).click();
  await operator.getByText('تم التحقق من تسجيل القرار نفسه.',{exact:true}).waitFor();
  assert.ok(reviewed);
  await coverage.checkpoint(operator);await operator.reload();
  await operator.getByText('لا توجد طلبات تغيير للعرض.',{exact:true}).waitFor();
  await recovered.page.getByRole('button',{name:'تحديث الحالة',exact:true}).click();
  await recovered.page.getByText('اعتُمد التغيير',{exact:true}).waitFor();

  phase='cross-device terminal readback and superseding request';
  const latest=await merchant();
  await latest.page.getByText('اعتُمد التغيير',{exact:true}).waitFor();
  await latest.page.getByText(`مرجع الطلب ${requestId}`,{exact:true}).waitFor();
  await latest.page.getByRole('button',{name:'بدء طلب جديد',exact:true}).click();
  await request(latest.page,rejectedWallet);
  await latest.page.getByText('بانتظار تحقق فريق المالية',{exact:true}).waitFor();
  await recovered.page.getByRole('button',{name:'تحديث الحالة',exact:true}).click();
  await recovered.page.getByText('بانتظار تحقق فريق المالية',{exact:true}).waitFor();
  await recovered.page.getByText(`مرجع المحفظة ${rejectedWallet}`,{exact:true}).waitFor();
  assert.equal(await recovered.page.getByText(`مرجع الطلب ${requestId}`,{exact:true}).count(),0);
  phase='rejected request';
  await operator.getByRole('button',{name:'تحديث الطلبات',exact:true}).click();
  const nextRow=operator.getByRole('region').filter({hasText:rejectedWallet});
  await nextRow.getByRole('button',{name:'مراجعة الطلب',exact:true}).click();
  await nextRow.getByRole('radio',{name:'رفض',exact:true}).check();
  await nextRow.getByLabel('سبب القرار',{exact:true}).fill('تعذّر إثبات الملكية');
  await nextRow.getByRole('button',{name:'تأكيد القرار',exact:true}).click();
  await nextRow.getByText('مرفوض',{exact:true}).waitFor();
  await recovered.page.getByRole('button',{name:'تحديث الحالة',exact:true}).click();
  await recovered.page.getByText('رُفض التغيير',{exact:true}).waitFor();
  await coverage.finish(latest.page);await latest.context.close();
  await coverage.finish(operator);await context.close();
  await coverage.finish(recovered.page);await recovered.context.close();
  console.log('PASS wallet ownership unknown outcome, cross-device recovery, approval and rejection');
 }finally{try{await coverage.finishAll();}finally{await browser.close();};}
})().catch(error=>{console.error('FAIL wallet ownership browser',phase,error);process.exitCode=1;});
