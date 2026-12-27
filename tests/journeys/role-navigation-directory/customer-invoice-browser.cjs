const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function run(){
 const root=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR,port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!root||!/^\d+$/.test(port))throw new Error('Synthetic preview configuration required');
 const [email,password]=readFileSync(root+'/customer.txt','utf8').trim().split('\n');
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  const fixtureStore={id:789,categoryId:null,name:'متجر الفاتورة التجريبي',city:'صنعاء',address:'شارع الاختبار',activity:'بقالة',
   acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:false,scheduleEnabled:false,
   openNow:true,timeZone:'Asia/Aden',weeklyHours:Array.from({length:7},()=>[])};
  const offer={id:903,storeId:789,title:'تمر الاختبار',priceMinor:450,currency:'YER',unit:'علبة',stockQty:5};
  await page.route(/\/public\/stores(?:\/789(?:\/items)?)?\?/,route=>{
   const path=new URL(route.request().url()).pathname;
   return route.fulfill({json:path.endsWith('/items')?[offer]:path.endsWith('/789')?fixtureStore:[fixtureStore]});
  });
  const button=name=>page.getByRole('button',{name,exact:true});
  await page.goto('http://customer.localhost:'+port);
  await button('حسابي').click();
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await button('دخول').click();
  await button('الرئيسية').click();
  const store=page.getByTestId(/^market-store-/).first();
  await store.waitFor();
  await store.getByRole('button',{name:/^فتح /}).first().click();
  await page.getByRole('button',{name:/^إضافة /}).first().click();
  await button('عرض فاتورة المتجر').click();
  const confirm=button('تأكيد الطلب');
  await confirm.waitFor();
  const before=await confirm.boundingBox();
  assert.ok(before&&before.y+before.height<=844,'Confirmation must be in the viewport');
  await page.mouse.move(180,400);await page.mouse.wheel(0,1200);
  const after=await confirm.boundingBox();
  assert.ok(after&&after.y+after.height<=844,'Confirmation must remain visible while scrolling');
  await button('إغلاق الفاتورة').click();
  console.log('PASS customer invoice action remains visible while reviewing');
  await page.close();
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e.message);process.exitCode=1});
