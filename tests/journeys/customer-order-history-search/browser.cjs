const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');

async function run(){
 const [origin,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await serveFixtureRole(page,origin,'customer');
  await page.goto(origin+'/?account=1');
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByRole('button',{name:'طلباتي',exact:true}).click();
  const card=id=>page.getByTestId('customer-history-order-'+id);
  const search=page.getByLabel('البحث في طلبات الحالة',{exact:true});
  await card(9424).waitFor();
  // Open order history from a cold route while account-only reads are unavailable.
  const unrelated=url=>['/wallet','/orders/checkout-attempts'].includes(url.pathname);
  let unrelatedReads=0;
  const unavailable=route=>{unrelatedReads++;return route.fulfill({status:403,json:{code:'forbidden'}})};
  await page.route(unrelated,unavailable);
  await page.reload();
  await card(9424).waitFor({timeout:10000});
  assert.equal(unrelatedReads,0,'order history should start without account or checkout reads');
  const methods=page.getByTestId('customer-order-handover-filter');
  await methods.getByRole('button',{name:'التوصيل',exact:true}).click();
  await card(9390).waitFor();
  assert.equal(await card(9424).count(),0);
  assert.equal(await card(9391).count(),0);
  await page.getByLabel('البحث في طلبات الحالة',{exact:true}).fill('توصيل');
  await card(9390).waitFor();
  await page.getByRole('button',{name:'مسح بحث الطلبات',exact:true}).click();
  await methods.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  await card(9424).waitFor();
  await page.getByRole('button',{name:'عرض طلبات أقدم',exact:true}).click();
  await card(9400).waitFor();
  await methods.getByRole('button',{name:'كل طرق التسليم',exact:true}).click();
  await card(9424).waitFor();
  await page.unroute(unrelated,unavailable);
  assert.equal(await card(9400).count(),0);
  let writes=0;
  page.on('request',request=>{if(!['GET','HEAD','OPTIONS'].includes(request.method()))writes++});
  await search.fill('ارز ابيض');
  await card(9400).waitFor();
  assert.equal(await card(9424).count(),0);
  const matches=value=>url=>url.pathname==='/orders/page'&&url.searchParams.get('search')===value;
  const fail=route=>route.fulfill({status:503,json:{code:'unavailable'}});
  const failMatch=matches('ارز خبز'),delayMatch=matches('خبز بر');
  await page.route(failMatch,fail);
  await search.fill('ارز خبز');
  await page.getByText('تعذرت قراءة الطلبات. لا يمكن عرض هذه الصفحة الآن.',{exact:true}).waitFor();
  assert.equal(await card(9400).count(),0);
  await page.unroute(failMatch,fail);
  await page.getByRole('button',{name:'إعادة قراءة الطلبات'}).click();
  await card(9400).waitFor();
  let release,started;
  const held=new Promise(resolve=>{release=resolve});
  const intercepted=new Promise(resolve=>{started=resolve});
  const delay=async route=>{
   const response=await route.fetch();
   started();
   await held;
   await route.fulfill({response});
  };
  await page.route(delayMatch,delay);
  try{
   await search.fill('خبز بر');
   await intercepted;
   await search.fill('٩٤٠٠');
   await card(9400).waitFor();
   const late=page.waitForResponse(response=>matches('خبز بر')(new URL(response.url())));
   release();
   await late;
   await card(9400).waitFor();
   assert.equal(await card(9401).count(),0);
  }finally{release();await page.unroute(delayMatch,delay)}
  await page.getByRole('button',{name:'مسح بحث الطلبات',exact:true}).click();
  await card(9424).waitFor();
  assert.equal(writes,0);
  console.log('Customer order history search, recovery and stale responses passed');
 }finally{await browser.close()}
}
run().catch(error=>{console.error(error);process.exitCode=1});
