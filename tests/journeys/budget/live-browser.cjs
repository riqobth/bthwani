// Read-only synthetic preview journey. No order or payment is submitted.
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const fs=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const dir=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
 const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!dir||!/^\d+$/.test(port))throw new Error('Synthetic preview configuration required');
 const origin='http://customer.localhost:'+port;
 const [email,password]=fs.readFileSync(dir+'/customer.txt','utf8').trim().split('\n');
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await page.goto(origin);
  await page.getByRole('button',{name:'حسابي',exact:true}).click();
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
  const stores=await (await page.request.get(origin+'/public/stores')).json();
  let store,offer;
  for(const candidate of stores){
   const response=await page.request.get(origin+'/public/stores/'+candidate.id+'/items');
   if(!candidate.acceptingOrders||!response.ok())continue;
   const items=await response.json();
   const item=items.find(x=>x.stockQty>0&&x.priceMinor>0);
   if(item){store=candidate;offer=item;break}
  }
  assert.ok(store&&offer,'An open synthetic Store with a paid offer is required');
  await page.goto(origin+'/store/'+store.id);
  await page.getByLabel('إضافة '+offer.title,{exact:true}).click();
  await page.getByRole('button',{name:'مقارنة السلة بميزانيتي',exact:true}).click();
  const field=page.getByLabel('ميزانية الأصناف',{exact:true});
  const compare=page.getByRole('button',{name:'مقارنة الأسعار الحالية',exact:true});
  assert.ok(await compare.isDisabled());
  await page.getByRole('button',{name:'استخدام إجمالي السلة كميزانية',exact:true}).click();
  assert.ok(await compare.isEnabled());
  await page.route('**/basket-budget-preview',route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
  await compare.click();
  await page.getByText('تعذرت المقارنة. أعد المحاولة.',{exact:true}).waitFor();
  const response=page.waitForResponse(r=>r.url().endsWith('/basket-budget-preview')&&r.request().method()==='POST');
  await compare.click();
  const result=await response;
  assert.equal(result.status(),200);
  assert.equal((await result.json()).remainingMinor,0);
  await page.getByText(/المتبقي من الميزانية/).waitFor();
  await field.fill('٠');
  assert.equal(await page.getByText(/المتبقي من الميزانية/).count(),0);
  await compare.click();
  await page.getByText(/تتجاوز السلة الميزانية بمقدار/).waitFor();
  for(const [width,mode] of [[320,'dark'],[390,'light'],[1024,'light']]){
   await page.setViewportSize({width,height:844});
   await page.emulateMedia({colorScheme:mode,reducedMotion:'reduce'});
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
   await field.scrollIntoViewIfNeeded();
   if(process.env.BTHWANI_BUDGET_SCREENSHOT&&width===390)
    await page.screenshot({path:process.env.BTHWANI_BUDGET_SCREENSHOT});
  }
  console.log('PASS live budget suggestion, failure, retry, overage and responsive layout');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error(e.message);process.exitCode=1});
