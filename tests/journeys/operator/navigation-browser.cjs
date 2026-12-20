const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

async function verify(){
 const [url,[email,password]]=JSON.parse(readFileSync(0,'utf8'));
 const origin=new URL(url);
 assert.equal(origin.protocol,'http:');
 assert.ok(['operator.localhost','127.0.0.1'].includes(origin.hostname)&&origin.port);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:1280,height:800}});
  if(process.env.BTHWANI_WORKTREE){
   const root=path.resolve(process.env.BTHWANI_WORKTREE,'apps/operator/dist');
   await page.route(url+'/**',route=>{
    const pathname=new URL(route.request().url()).pathname;
    if(pathname==='/')return route.fulfill({path:path.join(root,'index.html')});
    if(pathname.startsWith('/assets/')){
     const file=path.resolve(root,'.'+pathname);
     assert.ok(file.startsWith(root+path.sep));
     return route.fulfill({path:file});
    }
    return route.continue();
   });
  }
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByRole('heading',{name:'مركز العمليات',exact:true}).waitFor();
  await openOperatorSection(page,'نظرة عامة على التسويق');
  await page.getByText('الحملات الجارية',{exact:true}).waitFor();
  await page.getByRole('button',{name:'تثبيت القسم',exact:true}).click();
  await page.reload();
  await page.getByRole('button',{name:'إزالة القسم من المثبتة',exact:true}).waitFor();
  await page.getByText('الحملات الجارية',{exact:true}).waitFor();
  assert.match(await page.locator('.ant-menu-item-selected').innerText(),/نظرة عامة على التسويق/);
  const search=page.getByLabel('البحث في الأقسام والمتاجر والحملات وحالات الدعم',{exact:true});
  let reads=0;
  page.on('request',r=>{if(new URL(r.url()).pathname==='/operator/marketing/campaigns'&&r.method()==='GET')reads++});
  await search.fill('التسويق');
  await page.locator('.ant-select-item-option-content').getByText('نظرة عامة على التسويق',{exact:true}).waitFor();
  await search.fill('التسويق نتائج');
  await page.getByText('نتائج التسويق',{exact:true}).first().waitFor();
  assert.equal(reads,1,'search edits reuse the authorized campaign read');
  await search.fill('');
  const campaign={id:9001,storeId:9002,couponId:9003,revision:1,title:'حملة اختبار البحث',
   storeName:'متجر الاختبار',startsAt:'2026-01-01T00:00:00Z',endsAt:'2027-01-01T00:00:00Z',
   enabled:true,platformOptIn:true,featured:false};
  await page.route('**/operator/marketing/campaigns',r=>r.fulfill({json:[campaign]}));
  await search.fill('حملة اختبار البحث');
  await page.locator('.ant-select-item-option-content').getByText(campaign.title+' · '+campaign.storeName,{exact:true}).click();
  await page.getByText(campaign.title,{exact:true}).waitFor();
  assert.match(page.url(),/campaign=9001/);
  await page.unroute('**/operator/marketing/campaigns');
  await page.route('**/operator/marketing/campaigns',r=>r.fulfill({status:503}));
  await search.fill('التسويق');
  await page.getByText('تعذر تحميل بعض نتائج البحث.',{exact:true}).waitFor();
  await page.unroute('**/operator/marketing/campaigns');
  await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
  await search.fill('');
  await page.route('**/operator/marketing/campaigns',r=>r.fulfill({status:403}));
  await search.fill('التسويق');
  await page.getByText('بعض نتائج البحث غير متاحة لهذا الحساب.',{exact:true}).waitFor();
  await page.unroute('**/operator/marketing/campaigns');
  await page.route('**/operator/promotions/coupons',r=>r.fulfill({status:503,body:'unavailable'}));
  await search.fill('العروض والكوبونات');
  await page.locator('.ant-select-item-option-content').getByText('العروض والكوبونات',{exact:true}).click();
  await page.getByText('تعذر تحميل قائمة الكوبونات.',{exact:true}).waitFor();
  assert.equal(await page.getByText('No data',{exact:true}).count(),0);
  await page.unroute('**/operator/promotions/coupons');
  await page.getByRole('button',{name:'إعادة المحاولة'}).click();
  await page.getByText('كوبونات المتاجر المفعّلة بتمويل التاجر',{exact:true}).waitFor();
  await openOperatorSection(page,'نظرة عامة على التسويق');
  await page.locator('.ant-card').filter({hasText:'حملات مجدولة'}).getByRole('button',{name:'عرض الحملات'}).click();
  assert.match(page.url(),/state=scheduled/);
  await openOperatorSection(page,'مراجعة المتاجر');
  await page.route('**/operator/store-submissions',r=>r.fulfill({status:503}));
  await page.getByRole('button',{name:'تحديث القائمة'}).click();
  await page.getByText('تعذر تحميل طلبات مراجعة المتاجر.',{exact:true}).waitFor();
  await page.unroute('**/operator/store-submissions');
  await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
  await page.getByRole('button',{name:'تحديث القائمة'}).waitFor();
  await page.setViewportSize({width:390,height:844});
  await page.getByRole('button',{name:'فتح القائمة'}).click();
  await openOperatorSection(page,'نتائج التسويق');
  await page.getByRole('heading',{name:'نتائج التسويق',exact:true}).waitFor();
  await openOperatorSection(page,'دعم الطلبات');
  await page.getByRole('heading',{name:'دعم الطلبات',exact:true}).waitFor();
  await page.route('**/operator/marketing/campaigns',r=>r.fulfill({status:401}));
  await search.fill('التسويق');
  await page.getByRole('button',{name:'دخول',exact:true}).waitFor();
  console.log('Operator navigation, pins, search, failure recovery and compact drawer passed.');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error(e);process.exitCode=1});
