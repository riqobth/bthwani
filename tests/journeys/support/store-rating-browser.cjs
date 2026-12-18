const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
(async()=>{
 const [url,email,password,id,storeId,operatorCreds]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage();
  const root=path.resolve(process.env.BTHWANI_WORKTREE,'apps/customer/dist');
  await page.route(url+'/**',route=>{
   const p=new URL(route.request().url()).pathname;
   if(p==='/'||p==='/store/'+storeId)return route.fulfill({path:path.join(root,'index.html')});
   if(p.startsWith('/_expo/')||p.startsWith('/assets/')){
    const file=path.resolve(root,'.'+p);assert.ok(file.startsWith(root+path.sep));
    return route.fulfill({path:file});
   }
   return route.continue();
  });
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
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
  const opRoot=path.resolve(process.env.BTHWANI_WORKTREE,'apps/operator/dist');
  await op.route(url+'/**',route=>{
   const p=new URL(route.request().url()).pathname;
   if(p==='/')return route.fulfill({path:path.join(opRoot,'index.html')});
   if(p.startsWith('/assets/')){
    const file=path.resolve(opRoot,'.'+p);assert.ok(file.startsWith(opRoot+path.sep));
    return route.fulfill({path:file});
   }
   return route.continue();
  });
  await op.goto(url);
  await op.getByLabel('البريد الإلكتروني').fill(operatorCreds[0]);
  await op.getByLabel('كلمة المرور').fill(operatorCreds[1]);
  await op.getByRole('button',{name:'دخول'}).click();
  await op.getByRole('tab',{name:'مراجعات المتاجر',exact:true}).click();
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
  await page.reload();
  await page.getByText('نُشرت المراجعة',{exact:true}).waitFor();

  await page.goto(url+'/store/'+storeId);
  await page.getByText(/تقييم المتجر 4\.0 من 5/).waitFor();
  await page.getByText('مراجعات المتجر',{exact:true}).click();
  await page.getByText('تجربة متجر جيدة',{exact:true}).waitFor();
  console.log('PASS authenticated Store rating, review moderation, lost responses and public summary');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
