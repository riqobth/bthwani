const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
(async()=>{
 const [url,email,password,id,storeId]=JSON.parse(readFileSync(0,'utf8'));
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
  await page.goto(url+'/store/'+storeId);
  await page.getByText(/تقييم المتجر 4\.0 من 5/).waitFor();
  console.log('PASS authenticated Store rating, lost-response retry and public summary');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
