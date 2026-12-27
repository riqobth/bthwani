const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
// Read-only synthetic Merchant workspace.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
async function run(){
 const fixture=process.argv[2]==='--fixture';
 const [origin,email,password,storeName,storeId,stockItemId,lowItemId,emptyItemId]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,fixture?/^http:\/\/127\.0\.0\.1:[0-9]+$/:/^http:\/\/merchant\.localhost:[0-9]+$/);
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  if(fixture)await serveFixtureRole(page,origin,'merchant');
  await coverage.start(page,'merchant',origin);
  await page.goto(origin);
  assert.equal((await page.request.get(`${origin}/stores/9007199254740991/performance?days=7`)).status(),401);
  const expectedPath=storeId?`/stores/${storeId}/stock-priorities`:null;
  const performanceResponse=(days)=>r=>{
   if(r.request().method()!=='GET')return false;
   const u=new URL(r.url());
   return (expectedPath?u.pathname===expectedPath:/^\/stores\/\d+\/stock-priorities$/.test(u.pathname))&&u.searchParams.get('days')===String(days);
  };
  const first=page.waitForResponse(performanceResponse(7));
  const openDetails=async()=>{
   const expand=page.getByRole('button',{name:'تفاصيل المتجر والمخزون والإحصاءات',exact:true});
   const collapse=page.getByRole('button',{name:'إخفاء تفاصيل المتجر',exact:true});
   await expand.or(collapse).first().waitFor();
   if(await expand.isVisible())await expand.click();
   await collapse.waitFor();
   await page.getByTestId('merchant-store-performance').waitFor();
  };
  const returnToOverview=async()=>{
   await openMerchantSection(page,'نظرة عامة',storeName);
   await openDetails();
  };
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  if(fixture)await returnToOverview();
  else await openDetails();
  const current=page.getByTestId('merchant-current-orders');
  await current.getByText('بانتظار القبول',{exact:true}).waitFor();
  if(storeId){
   const intake=page.getByTestId('merchant-intake-status');
   const profileRoute=url=>url.pathname===`/stores/${storeId}/draft`;
   const availabilityRoute=url=>url.pathname===`/stores/${storeId}/availability`;
   const draft=async route=>{
    const response=await route.fetch();
    await route.fulfill({response,json:{...await response.json(),stage:'draft'}});
   };
   const unavailable=route=>route.fulfill({status:503,json:{error:'unavailable'}});
   await page.route(profileRoute,draft);
   await page.route(availabilityRoute,unavailable);
   const refresh=intake.getByRole('button',{name:'تحديث حالة الاستقبال',exact:true});
   try{
    await refresh.click();
    await intake.getByText('تعذّر التحقق من إعدادات الاستقبال. حدّث الحالة للمحاولة مجددًا.',{exact:true}).waitFor();
    await intake.getByRole('button',{name:'فتح بيانات المتجر',exact:true}).waitFor();
    assert.equal(await intake.getByText('تسمح إعدادات الاستقبال الحالية بطلبات جديدة.',{exact:true}).count(),0);
    await intake.getByRole('button',{name:'فتح بيانات المتجر',exact:true}).click();
    await page.getByLabel('اسم المتجر',{exact:true}).waitFor();
    await returnToOverview();
   }finally{await page.unroute(profileRoute,draft);await page.unroute(availabilityRoute,unavailable)}
   await refresh.click();
   await intake.getByText('تسمح إعدادات الاستقبال الحالية بطلبات جديدة.',{exact:true}).waitFor();
  }
  const summaryRoute=u=>/^\/stores\/\d+\/orders\/summary$/.test(u.pathname);
  const fail=r=>r.fulfill({status:503,json:{error:'unavailable'}});
  await page.route(summaryRoute,fail);
  await current.getByRole('button',{name:'تحديث أعداد الطلبات',exact:true}).click();
  await current.getByText('تعذّر قراءة أعداد الطلبات. حدّث للمحاولة مجددًا.',{exact:true}).waitFor();
  await page.unroute(summaryRoute,fail);
  const summaryRead=page.waitForResponse(r=>summaryRoute(new URL(r.url()))&&r.status()===200);
  await current.getByRole('button',{name:'تحديث أعداد الطلبات',exact:true}).click();
  const summary=await (await summaryRead).json();
  if(storeId)assert.equal(summary.storeId,storeId);
  await current.getByText('بانتظار القبول',{exact:true}).waitFor();
  if(summary.pending>0){
   const pendingRead=page.waitForResponse(r=>/^\/stores\/\d+\/orders\/page$/.test(new URL(r.url()).pathname)&&new URL(r.url()).searchParams.get('state')==='pending');
   await current.getByRole('button',{name:'عرض الطلبات بانتظار القبول',exact:true}).click();
   const pendingResponse=await pendingRead;
   assert.equal(pendingResponse.status(),200);
   const pending=await pendingResponse.json();
   assert.ok(pending.items.length>0&&pending.items.every(order=>order.status==='pending'&&order.storeId===summary.storeId));
   await page.getByRole('button',{name:'بانتظار القبول',exact:true}).waitFor();
   await returnToOverview();
  }
  const response=await first;
  assert.equal(response.status(),200);
  const {performance}=await response.json();
  const responseUrl=new URL(response.url());
  const requestedId=Number(responseUrl.pathname.match(/^\/stores\/(\d+)\/stock-priorities$/)[1]);
  if(storeId)assert.equal(String(requestedId),String(storeId));
  assert.equal(performance.storeId,requestedId);
  assert.equal(performance.days,7);
  assert.equal(Date.parse(performance.until)-Date.parse(performance.from),604800000);
  await page.getByText(/النهاية غير مشمولة، بتوقيت عدن/).waitFor();
  assert.ok(Array.isArray(performance.completedSales)&&Array.isArray(performance.topItems));
  const total=Object.values(performance.counts).reduce((a,b)=>a+b,0);
  await page.getByText(`إجمالي الطلبات ${total}`,{exact:true}).waitFor();
  const period30=page.getByRole('button',{name:'آخر 30 يومًا',exact:true});
  const thirty=page.waitForResponse(performanceResponse(30));
  await period30.click();
  const response30=await thirty;
  assert.equal(response30.status(),200);
  const {performance:performance30}=await response30.json();
  assert.equal(performance30.storeId,requestedId);
  assert.equal(performance30.days,30);
  assert.equal(Date.parse(performance30.until)-Date.parse(performance30.from),2592000000);
  await page.getByText(/النهاية غير مشمولة، بتوقيت عدن/).waitFor();
  const total30=Object.values(performance30.counts).reduce((a,b)=>a+b,0);
  await page.getByText(`إجمالي الطلبات ${total30}`,{exact:true}).waitFor();
  assert.equal(await period30.getAttribute('aria-pressed'),'true');
  const refresh=page.waitForResponse(performanceResponse(30));
  await page.getByRole('button',{name:'تحديث أداء المتجر',exact:true}).click();
  const refreshed=await refresh;
  assert.equal(refreshed.status(),200);
  assert.equal((await refreshed.json()).performance.days,30);
  const performanceReceivedAt=page.getByText(/وقت استلام قراءة أداء المتجر ·/);
  await performanceReceivedAt.waitFor();
  const performancePath=url=>/^\/stores\/\d+\/stock-priorities$/.test(url.pathname);
  const performanceRoute=url=>performancePath(url)&&url.searchParams.get('days')==='30';
  const failPerformance=route=>route.fulfill({status:503,json:{error:'unavailable'}});
  await page.route(performanceRoute,failPerformance);
  await page.getByRole('button',{name:'تحديث أداء المتجر',exact:true}).click();
  await page.getByText('تعذّرت قراءة أداء المتجر.',{exact:true}).waitFor();
  assert.equal(await performanceReceivedAt.count(),0,'A failed performance read must clear its receipt time');
  await page.unroute(performanceRoute,failPerformance);
  const recoveredPerformance=page.waitForResponse(performanceResponse(30));
  await page.getByRole('button',{name:'تحديث أداء المتجر',exact:true}).click();
  assert.equal((await recoveredPerformance).status(),200);
  await performanceReceivedAt.waitFor();
  assert.equal((await page.request.get(`${origin}/stores/9007199254740991/performance?days=7`)).status(),404);
  assert.equal((await page.request.get(`${origin}/stores/9007199254740991/performance?days=14`)).status(),400);
  if(lowItemId){
   const signal=page.getByTestId('merchant-stock-review');
   const received=signal.getByText(/وقت استلام قراءة المخزون/);
   await received.waitFor();
   const itemRoute=url=>url.pathname===`/stores/${storeId}/items`;
   const fail=route=>route.fulfill({status:503,json:{error:'unavailable'}});
   await page.route(itemRoute,fail);
   await signal.getByRole('button',{name:'تحديث إشارات المخزون',exact:true}).click();
   await signal.getByText('تعذّر قراءة إشارات المخزون الحالية.',{exact:true}).waitFor();
   assert.equal(await received.count(),0);
   await page.unroute(itemRoute,fail);
   await signal.getByRole('button',{name:'تحديث إشارات المخزون',exact:true}).click();
   await received.waitFor();
   if(emptyItemId){
    await signal.getByRole('button',{name:'عرض الأصناف النافدة',exact:true}).click();
    await page.getByTestId('catalog-offer-'+emptyItemId).waitFor();
    assert.equal(await page.getByTestId('catalog-offer-'+lowItemId).count(),0);
    await returnToOverview();
   }
   await signal.getByRole('button',{name:'عرض الأصناف منخفضة المخزون',exact:true}).click();
   await page.getByRole('button',{name:'عرض جميع المنتجات',exact:true}).waitFor();
   await page.getByTestId('catalog-offer-'+lowItemId).waitFor();
   if(emptyItemId)assert.equal(await page.getByTestId('catalog-offer-'+emptyItemId).count(),0);
   if(fixture)await returnToOverview();
  }
  if(stockItemId){
   const index=performance30.topItems.findIndex(item=>item.itemId===stockItemId);
   assert.ok(index>=0,'fixture item must appear in the performance ranking');
   const stockRead=page.waitForResponse(r=>new URL(r.url()).pathname===`/stores/${storeId}/items/${stockItemId}/stock`&&r.request().method()==='GET');
   await page.getByTestId('performance-top-item-'+index)
    .getByRole('button',{name:'عرض المخزون الحالي',exact:true}).click();
   assert.equal((await stockRead).status(),200);
   await page.getByText('تفاصيل المخزون',{exact:true}).waitFor();
   await page.getByRole('button',{name:'تحديث تفاصيل المخزون',exact:true}).waitFor();
  }
  if(!fixture){
   await page.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click();
   await page.waitForURL(u=>u.searchParams.get('section')==='catalog');
   await page.getByRole('heading',{name:'عروض المتجر والمخزون',exact:true}).waitFor();
   await coverage.checkpoint(page);await page.reload();
   await page.getByRole('heading',{name:'عروض المتجر والمخزون',exact:true}).waitFor();
   assert.equal(new URL(page.url()).searchParams.get('section'),'catalog');
  }
  console.log('Merchant authorized performance, period selection and refresh passed');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
run().catch(e=>{console.error(e);process.exitCode=1});
