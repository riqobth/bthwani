const { chromium } = require('playwright');
const { readFileSync } = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

async function verify() {
 const [url, customer, captain] = JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser = await chromium.launch({headless:true});
 try {
  async function open(role,[email,password]){
   const page=await browser.newPage({viewport:{width:390,height:844}});
   const root=path.resolve(process.env.BTHWANI_WORKTREE,'apps',role,'dist');
   // Serve the real role bundle at the fixture origin. API and Kratos requests
   // go directly to the running server with separate browser cookie jars.
   await page.route(url+'/**',route=>{
    const pathname=new URL(route.request().url()).pathname;
    if(pathname==='/')return route.fulfill({path:path.join(root,'index.html')});
    if(pathname.startsWith('/_expo/')||pathname.startsWith('/assets/')){
     const file=path.resolve(root,'.'+pathname);
     assert.ok(file.startsWith(root+path.sep));
     return route.fulfill({path:file});
    }
    return route.continue();
   });
   await page.goto(url);
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByText('دخول',{exact:true}).click();
   return page;
  }
  const courier=await open('captain',captain);
  const buyer=await open('customer',customer);
  const show=courier.getByText('عرض رمز التسليم',{exact:true});
  await show.waitFor();
  const code=courier.getByText(/^[0-9a-f]{8}$/);
  assert.equal(await code.count(),0);
  await show.click();
  const proof=await code.innerText();
  await courier.getByText('إخفاء الرمز',{exact:true}).click();
  await code.waitFor({state:'hidden'});
  await buyer.getByLabel('رمز التسليم').fill(proof);
  await buyer.getByText('تأكيد استلام الطلب',{exact:true}).click();
  await buyer.getByText('تم التسليم',{exact:true}).waitFor();
  await courier.getByText('لا توجد مهام متاحة حاليًا.',{exact:true}).waitFor();
  for(const page of [buyer,courier]){
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   await page.getByText('تسجيل الخروج',{exact:true}).click();
   await page.getByText('دخول',{exact:true}).waitFor();
  }
 }finally{await browser.close()}
}
verify().catch(error=>{console.error('Delivery browser check failed',error.stack.split('\n').filter(line=>line.includes('delivery-browser.cjs:')).join('\n'));process.exitCode=1});
