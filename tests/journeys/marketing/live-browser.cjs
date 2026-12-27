// Synthetic local preview only. Creates a coupon and campaign, then pauses the campaign.
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
const fs=require('node:fs');
const assert=require('node:assert/strict');

(async()=>{
 const fixture=process.argv[2]==='--fixture';
 const input=fixture?JSON.parse(fs.readFileSync(0,'utf8')):null;
 const dir=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
 const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!fixture&&(!dir||!/^\d+$/.test(port)))throw new Error('Synthetic preview configuration required');
 const origin=role=>fixture?input.origin:'http://'+role+'.localhost:'+port;
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const login=async(role)=>{
   const page=await browser.newPage({viewport:{width:1024,height:800}});
   const [email,password]=fixture?input[role]:fs.readFileSync(dir+'/'+role+'.txt','utf8').trim().split('\n');
   if(fixture){await serveFixtureRole(page,origin(role),role);await coverage.start(page,role,origin(role));}
   await page.goto(origin(role));
   await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
   await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
   await page.getByText('دخول',{exact:true}).click();
   return page;
  };
  const merchant=await login('merchant');
  await merchant.getByRole('button',{name:'نظرة عامة',exact:true}).waitFor({timeout:30000});
  const stores=await (await merchant.request.get(origin('merchant')+'/stores')).json();
  const published=await (await merchant.request.get(origin('merchant')+'/public/stores')).json();
  const store=stores.find(s=>published.some(p=>p.id===s.id));
  assert.ok(store,'Published synthetic Store required');
  // Pause campaigns created by earlier runs of this synthetic browser test.
  const previous=await (await merchant.request.get(origin('merchant')+'/stores/'+store.id+'/marketing/campaigns')).json();
  for(const old of previous.filter(c=>/^حملة اختبار M[0-9A-F]{10}$/.test(c.title)&&c.enabled)){
   const r=await merchant.request.post(origin('merchant')+'/stores/'+store.id+'/marketing/campaigns/'+old.id+'/state',{
    headers:{Origin:origin('merchant')},data:{revision:old.revision,enabled:false,platformOptIn:false}
   });
   assert.equal(r.status(),200);
  }
  const code='M'+require('node:crypto').randomBytes(5).toString('hex').toUpperCase();
  const couponResponse=await merchant.request.post(origin('merchant')+'/stores/'+store.id+'/coupons',{
   headers:{Origin:origin('merchant')},data:{code,title:'خصم اختبار التسويق',discountType:'percent_bps',discountValue:1000,minSubtotalMinor:0,active:true}
  });
  assert.equal(couponResponse.status(),201);
  await openMerchantSection(merchant,'التسويق',store.name);
  const form=merchant.getByTestId('merchant-coupons-panel');
  await form.getByRole('button',{name:'مبلغ ثابت'}).click();
  await form.getByLabel('قيمة الخصم (بالوحدة الصغرى)').fill('50000');
  await form.getByText(/يتحمل المتجر 500.00 YER/).waitFor();
  await form.getByLabel('حد الاستخدام (اختياري)').fill('3');
  await form.getByText(/أقصى خصم للاستخدامات المتبقية للكوبون 1,500.00 YER/).waitFor();
  await merchant.getByRole('button',{name:'الحملات',exact:true}).click();
  await merchant.getByText(/فرصة للنمو/).waitFor();
  await merchant.getByRole('button',{name:'إنشاء حملة',exact:true}).click();
  await merchant.getByRole('button',{name:new RegExp(code)}).click();
  const title='حملة اختبار '+code;
  await merchant.getByLabel('عنوان الحملة').fill(title);
  await merchant.getByRole('button',{name:'السماح بعرض الحملة في المنصة',exact:true}).click();
  await merchant.getByRole('button',{name:'مراجعة الحملة',exact:true}).click();
  await merchant.getByText(/يتحمل المتجر الخصم/).waitFor();
  await merchant.getByText(/لا يوجد سقف إجمالي ثابت/).waitFor();
  await merchant.getByText(/فترة الظهور الممكنة/).waitFor();
  const previewWrites=[];
  const watchPreview=r=>{if(r.method()==='POST'&&new URL(r.url()).pathname.endsWith('/marketing/campaigns'))previewWrites.push(r.url())};
  merchant.on('request',watchPreview);
  await merchant.getByRole('button',{name:'تفاصيل العرض',exact:true}).click();
  await merchant.getByText('رمز الكوبون '+code,{exact:true}).waitFor();
  await merchant.getByText('خصم 10٪',{exact:true}).waitFor();
  await merchant.getByRole('button',{name:'إغلاق تفاصيل العرض',exact:true}).click();
  assert.deepEqual(previewWrites,[],'campaign preview must not publish');
  merchant.off('request',watchPreview);

  const createRoute=url=>/\/stores\/\d+\/marketing\/campaigns$/.test(url.pathname);
  let campaign,createWrites=0,failedRead=false;
  await merchant.route(createRoute,async route=>{
   if(route.request().method()!=='POST'){
    if(campaign&&!failedRead){failedRead=true;await route.fulfill({status:503});return}
    await route.continue();return;
   }
   createWrites++;
   const response=await route.fetch();assert.equal(response.status(),201);
   campaign=await response.json();
   await route.abort('failed');
  });
  await merchant.getByRole('button',{name:'تأكيد إنشاء الحملة',exact:true}).click();
  await merchant.getByText('تعذرت قراءة الحملات. أعد التحميل قبل التعديل.').waitFor();
  assert.equal(await merchant.getByRole('button',{name:'تأكيد إنشاء الحملة',exact:true}).count(),0);
  await merchant.getByRole('button',{name:'تحميل الحملات',exact:true}).click();
  await merchant.getByText(/وجدنا حملة مرتبطة بهذا الكوبون/).waitFor();
  assert.equal(createWrites,1);
  assert.equal(await merchant.getByRole('button',{name:'تأكيد إنشاء الحملة',exact:true}).count(),0);
  await merchant.unroute(createRoute);
  await merchant.getByText(title,{exact:true}).waitFor();
  const merchantCard=merchant.getByTestId('merchant-campaign-'+campaign.id);
  await merchantCard.getByRole('button',{name:'عرض رابط الحملة',exact:true}).click();
  const sharedLink=merchantCard.getByText(new RegExp('/store/'+store.id+'[?]campaign='+campaign.id+'$'));
  await sharedLink.waitFor();
  const campaignLink=(await sharedLink.textContent()).trim();
  assert.equal(new URL(campaignLink).pathname,'/store/'+store.id);
  const operator=await login('operator');
  await openOperatorSection(operator,'نظرة عامة على التسويق');
  await operator.getByText('قيمة الخصومات',{exact:true}).waitFor();
  await operator.getByText('الإبراز',{exact:true}).waitFor();
  await operator.getByRole('button',{name:'مراجعة الفرص'}).click();
  await operator.waitForURL('**/marketing-campaigns?state=ready');
  await operator.getByRole('row').filter({has:operator.getByText(title,{exact:true})}).getByText('مؤهلة الآن',{exact:true}).waitFor();
  await operator.getByRole('button',{name:'عرض كل الحملات'}).click();
  const row=operator.getByRole('row').filter({has:operator.getByText(title,{exact:true})});
  let featureWrites=0,featureCommitted=false,featureReadFailed=false;
  const featureRoute=url=>/\/operator\/marketing\/campaigns(?:\/\d+\/feature)?$/.test(url.pathname);
  await operator.route(featureRoute,async route=>{
   if(route.request().method()==='POST'){
    featureWrites++;
    const response=await route.fetch();assert.equal(response.status(),200);
    featureCommitted=true;await route.abort('failed');return;
   }
   if(featureCommitted&&!featureReadFailed){featureReadFailed=true;await route.fulfill({status:503});return}
   await route.continue();
  });
  await row.getByRole('button',{name:'تمييز الحملة',exact:true}).click();
  await operator.getByText('تأكيد',{exact:true}).click();
  await operator.getByText(/تعذرت قراءة البيانات أو تأكيد التغيير/).waitFor();
  assert.equal(await row.count(),0);
  await operator.getByRole('button',{name:'تحديث حملات المنصة',exact:true}).click();
  await row.getByText('مميزة',{exact:true}).waitFor();
  assert.equal(featureWrites,1);
  await row.getByRole('button',{name:'إزالة التمييز',exact:true}).click();
  await operator.getByText('تأكيد',{exact:true}).click();
  await operator.getByText('الحالة المطلوبة ظاهرة في القائمة المحدثة. لم نرسل تغييرًا آخر.').waitFor();
  await row.getByText('مؤهلة الآن',{exact:true}).waitFor();
  assert.equal(featureWrites,2);
  await operator.unroute(featureRoute);
  await row.getByRole('button',{name:'تمييز الحملة',exact:true}).click();
  await operator.getByText('تأكيد',{exact:true}).click();
  await row.getByText('مميزة',{exact:true}).waitFor();
  const customer=await browser.newPage({viewport:{width:390,height:844}});
  if(fixture){await serveFixtureRole(customer,origin('customer'),'customer');await coverage.start(customer,'customer',origin('customer'));}
  await customer.goto(origin('customer'));
  await customer.getByText(title,{exact:true}).waitFor();
  const openMarketCampaign=async()=>{
   await customer.bringToFront();
   const card=customer.getByTestId('marketing-campaign-'+campaign.id);
   const pill=customer.getByRole('button',{name:title+' · '+store.name,exact:true});
   await pill.waitFor();
   if(!(await card.count()))await pill.click();
   await card.waitFor();
  };
  await openMarketCampaign();
  const foreground=async page=>page.evaluate(()=>{
   Object.defineProperty(document,'visibilityState',{configurable:true,value:'hidden'});
   document.dispatchEvent(new Event('visibilitychange'));
   Object.defineProperty(document,'visibilityState',{configurable:true,value:'visible'});
   document.dispatchEvent(new Event('visibilitychange'));
   delete document.visibilityState;
  });
  const featuredRoute=url=>url.pathname==='/public/marketing/campaigns';
  let releaseOld,startedOld,finishedOld,featuredReads=0;
  const oldStarted=new Promise(resolve=>{startedOld=resolve});
  const oldFinished=new Promise(resolve=>{finishedOld=resolve});
  const holdOld=new Promise(resolve=>{releaseOld=resolve});
  await customer.route(featuredRoute,async route=>{
   if(featuredReads++!==0){await route.fulfill({status:503});return}
   const response=await route.fetch();startedOld();
   await holdOld;await route.fulfill({response});finishedOld();
  });
  await foreground(customer);
  await oldStarted;
  await foreground(customer);
  await customer.getByTestId('marketing-campaign-'+campaign.id).waitFor({state:'detached',timeout:5000});
  releaseOld();await oldFinished;
  await customer.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
  assert.equal(await customer.getByTestId('marketing-campaign-'+campaign.id).count(),0,'late feed must stay hidden');
  await customer.unroute(featuredRoute);
  await foreground(customer);
  await customer.getByTestId('marketing-campaign-'+campaign.id).waitFor();
  let expiryReads=0;
  await customer.route(featuredRoute,async route=>{
   const response=await route.fetch(),rows=await response.json();
   const endsAt=new Date(Date.now()+(expiryReads++===0?2000:-1000)).toISOString();
   await route.fulfill({response,json:rows.map(row=>row.id===campaign.id?{...row,endsAt}:row)});
  });
  const firstExpiry=customer.waitForResponse(r=>featuredRoute(new URL(r.url())));
  await foreground(customer);await firstExpiry;
  await customer.getByTestId('marketing-campaign-'+campaign.id).waitFor();
  const nextExpiry=customer.waitForResponse(r=>featuredRoute(new URL(r.url())));
  await customer.getByTestId('marketing-campaign-'+campaign.id).waitFor({state:'detached',timeout:10000});
  await nextExpiry;
  assert.equal(expiryReads,2);
  await customer.unroute(featuredRoute);
  await foreground(customer);
  await customer.getByTestId('marketing-campaign-'+campaign.id).waitFor();
  await customer.getByRole('button',{name:'جميع العروض المروّجة',exact:true}).click();
  await customer.waitForURL(url=>url.searchParams.get('campaigns')==='1');
  await customer.getByText('جميع العروض المروّجة',{exact:true}).waitFor();
  await customer.goBack();
  await customer.waitForURL(url=>!url.searchParams.has('campaigns')&&url.pathname==='/');
  await customer.getByText(title,{exact:true}).waitFor();
  await customer.goForward();
  await customer.waitForURL(url=>url.searchParams.get('campaigns')==='1');
  await customer.getByText('جميع العروض المروّجة',{exact:true}).waitFor();
  const pageRoute=url=>url.pathname==='/public/marketing/campaigns/page';
  await customer.route(pageRoute,route=>route.fulfill({status:503}));
  await customer.getByRole('button',{name:'تحديث قائمة العروض',exact:true}).click();
  await customer.getByText('تعذّر تحديث العروض.',{exact:true}).waitFor();
  assert.equal(await customer.getByTestId('marketing-campaign-'+campaign.id).count(),0);
  await customer.unroute(pageRoute);
  await customer.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
  await customer.getByTestId('marketing-campaign-'+campaign.id).waitFor();
  const listed=customer.getByTestId('marketing-campaign-'+campaign.id);
  await listed.getByRole('button',{name:'تفاصيل العرض',exact:true}).click();
  await listed.getByRole('button',{name:'زيارة المتجر',exact:true}).click();
  await customer.waitForURL(url=>url.pathname==='/store/'+store.id);
  await customer.getByRole('button',{name:'العودة إلى العروض',exact:true}).waitFor();
  await customer.goBack();
  await customer.waitForURL(url=>url.searchParams.get('campaigns')==='1');
  await customer.getByText('جميع العروض المروّجة',{exact:true}).waitFor();
  await customer.getByRole('button',{name:'العودة إلى السوق',exact:true}).click();
  await customer.getByText(title,{exact:true}).waitFor();
  await openMarketCampaign();
  const campaignCard=customer.getByTestId('marketing-campaign-'+campaign.id);
  await campaignCard.getByText('رمز الكوبون '+code,{exact:true}).waitFor({timeout:10000}).catch(async error=>{
   console.error('Campaign details:',await campaignCard.innerText());throw error;
  });
  const detailRoute=url=>new RegExp('/public/stores/'+store.id+'/marketing/campaigns/'+campaign.id+'$').test(url.pathname);
  await customer.route(detailRoute,route=>route.fulfill({status:404}));
  await campaignCard.getByRole('button',{name:'تحديث تفاصيل العرض'}).click();
  await campaignCard.getByText('العرض غير متاح أو تعذّر تحديثه.',{exact:true}).waitFor();
  assert.equal(await campaignCard.getByText('رمز الكوبون '+code,{exact:true}).count(),0);
  await customer.unroute(detailRoute);
  await customer.route(detailRoute,async route=>{
   const response=await route.fetch(),detail=await response.json();
   await route.fulfill({response,json:{...detail,startsAt:new Date(Date.now()-60000).toISOString(),endsAt:new Date(Date.now()-1000).toISOString()}});
  });
  await campaignCard.getByRole('button',{name:'إعادة محاولة تحديث العرض'}).click();
  await campaignCard.getByText('العرض غير متاح أو تعذّر تحديثه.',{exact:true}).waitFor();
  assert.equal(await campaignCard.getByText('رمز الكوبون '+code,{exact:true}).count(),0);
  await customer.unroute(detailRoute);
  let expiringReads=0;
  await customer.route(detailRoute,async route=>{
   if(expiringReads++>0){await route.fulfill({status:404});return}
   const response=await route.fetch(),detail=await response.json();
   await route.fulfill({response,json:{...detail,startsAt:new Date(Date.now()-60000).toISOString(),endsAt:new Date(Date.now()+5000).toISOString()}});
  });
  await campaignCard.getByRole('button',{name:'إعادة محاولة تحديث العرض'}).click();
  await campaignCard.getByText('رمز الكوبون '+code,{exact:true}).waitFor();
  await campaignCard.getByText('العرض غير متاح أو تعذّر تحديثه.',{exact:true}).waitFor({timeout:15000});
  assert.equal(await campaignCard.getByText('رمز الكوبون '+code,{exact:true}).count(),0);
  assert.equal(expiringReads,2);
  await customer.unroute(detailRoute);
  await campaignCard.getByRole('button',{name:'إعادة محاولة تحديث العرض'}).click();
  await campaignCard.getByText('رمز الكوبون '+code,{exact:true}).waitFor();
  await campaignCard.getByRole('button',{name:'زيارة المتجر'}).click();
  await customer.waitForURL(url=>url.pathname==='/store/'+store.id);
  await customer.getByText(title,{exact:true}).first().waitFor();
  const campaignUrl=new URL(campaignLink);
  await customer.goto(origin('customer')+campaignUrl.pathname+campaignUrl.search);
  const offers=await (await customer.request.get(origin('customer')+'/public/stores/'+store.id+'/items')).json();
  const offer=offers.find(o=>o.stockQty>0);
  assert.ok(offer,'Stocked synthetic offer required');
  await customer.getByRole('button',{name:'إضافة '+offer.title,exact:true}).first().click();
  await customer.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
  await customer.getByRole('button',{name:'ربط الطلب بالحملة',exact:true}).click();
  await customer.getByRole('button',{name:'إلغاء ربط الطلب بالحملة',exact:true}).click();
  await customer.getByRole('button',{name:'ربط الطلب بالحملة',exact:true}).waitFor();

  const storeRoute=url=>url.pathname==='/public/stores/'+store.id+'/marketing/campaigns';
  await customer.route(storeRoute,route=>route.fulfill({status:503}));
  await foreground(customer);
  await customer.getByTestId('marketing-campaign-'+campaign.id).waitFor({state:'detached',timeout:5000});
  await customer.unroute(storeRoute);
  await foreground(customer);
  await customer.getByTestId('marketing-campaign-'+campaign.id).waitFor();
  await openOperatorSection(operator,'نتائج التسويق');
  await operator.getByText(/الطلبات المكتملة حسب تاريخ إنشائها/).waitFor();
  await operator.getByRole('columnheader',{name:'استردادات مسجلة',exact:true}).waitFor();
  const card=merchant.getByTestId('merchant-campaign-'+campaign.id);
  const pause=card.getByRole('button',{name:'إيقاف ظهور الحملة',exact:true});
  const stateResponse=()=>merchant.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname.endsWith('/'+campaign.id+'/state'));
  await card.getByText('تمويل الخصم من المتجر',{exact:true}).waitFor();
  let writes=0;
  const countWrite=r=>{if(r.method()==='POST'&&new URL(r.url()).pathname.endsWith('/'+campaign.id+'/state'))writes++};
  merchant.on('request',countWrite);
  await pause.click();
  await card.getByText('إيقاف الظهور لا يوقف صلاحية الكوبون عند الدفع.',{exact:true}).waitFor();
  await card.getByRole('button',{name:'إلغاء التغيير',exact:true}).click();
  assert.equal(writes,0);
  await pause.click();
  let pending=stateResponse();await card.getByRole('button',{name:'تأكيد تغيير الظهور',exact:true}).click();let state=await pending;
  if(state.status()===409){
   await merchant.getByText(/تعذر تأكيد التغيير/).waitFor();
   await pause.click();
   pending=stateResponse();await card.getByRole('button',{name:'تأكيد تغيير الظهور',exact:true}).click();state=await pending;
  }
  merchant.off('request',countWrite);
  assert.equal(state.status(),200);
  await card.getByText(/متوقفة/).waitFor();
  const publicRows=await (await customer.request.get(origin('customer')+'/public/marketing/campaigns')).json();
  assert.ok(!publicRows.some(c=>c.id===campaign.id));
  const validate=await customer.request.post(origin('customer')+'/public/stores/'+store.id+'/coupons/validate',{
   headers:{Origin:origin('customer')},data:{code,subtotalMinor:10000,currency:'YER'}
  });
  assert.equal(validate.status(),200);assert.equal((await validate.json()).valid,true);
  await card.getByRole('button',{name:'استئناف ظهور الحملة',exact:true}).click();
  pending=stateResponse();await card.getByRole('button',{name:'تأكيد تغيير الظهور',exact:true}).click();
  assert.equal((await pending).status(),200);
  await card.getByRole('button',{name:'إيقاف ظهور الحملة',exact:true}).waitFor();
  const resumed=await (await customer.request.get(origin('customer')+'/public/marketing/campaigns')).json();
  assert.ok(resumed.some(c=>c.id===campaign.id));
  const withdraw=card.getByRole('button',{name:'سحب إذن المنصة',exact:true});
  merchant.on('request',countWrite);const before=writes;
  await withdraw.click();
  await card.getByText('سيُسحب إذن عرض الحملة في المنصة.',{exact:true}).waitFor();
  await card.getByRole('button',{name:'إلغاء التغيير',exact:true}).click();
  assert.equal(writes,before);
  await withdraw.click();
  pending=stateResponse();await card.getByRole('button',{name:'تأكيد تغيير إذن المنصة',exact:true}).click();
  assert.equal((await pending).status(),200);
  merchant.off('request',countWrite);
  await card.getByRole('button',{name:'السماح للمنصة بالعرض',exact:true}).waitFor();
  const withdrawn=await (await customer.request.get(origin('customer')+'/public/marketing/campaigns')).json();
  assert.ok(!withdrawn.some(c=>c.id===campaign.id));
  const reportRoute=url=>url.pathname.endsWith('/marketing/results');
  await merchant.route(reportRoute,async route=>{
   const response=await route.fetch();
   const snapshot=await response.json();
   await route.fulfill({response,json:{...snapshot,rows:[{campaignId:campaign.id,currency:'YER',completedOrders:3,
    salesMinor:5903,discountMinor:606,settledOrders:3,settledMinor:5903,refundedOrders:1,refundMinor:1800,linkedOrders:2,returningCustomers:1,platformRevenueMinor:null}]}});
  });
  const stockRoute=url=>url.pathname==='/stores/'+store.id+'/stock-priorities';
  let scenario='empty';
  await merchant.route(stockRoute,async route=>{
   if(new URL(route.request().url()).searchParams.get('days')==='30'){
    await route.fulfill({status:503});return;
   }
   const response=await route.fetch();
   const {performance}=await response.json();
   const item={itemId:1,title:'خبز',unit:'رغيف',orderCount:3};
   await route.fulfill({response,json:{performance:{...performance,
    counts:{pending:0,accepted:0,ready:0,completed:3,cancelled:scenario==='cancelled'?4:0,rejected:0},
    completedSales:[{currency:'YER',orderCount:3,totalMinor:5903}],topItems:[{...item,quantity:4}]},
    priorities:scenario==='empty'?[{...item,stockQty:0,attention:'empty'}]:[]}});
  });
  await merchant.getByRole('button',{name:'النتائج',exact:true}).click();
  await merchant.getByText(/راجع أسباب الاسترداد/).waitFor();
  await merchant.getByText(/تسويات مطابقة قبل الاسترداد · 3/).waitFor();
  await merchant.getByText(/راجع مخزون «خبز»/).waitFor();
  scenario='cancelled';
  await merchant.getByRole('button',{name:'تحديث النتائج',exact:true}).click();
  await merchant.getByText(/راجع أسباب الإلغاء والرفض/).waitFor();
  scenario='available';
  await merchant.getByRole('button',{name:'تحديث النتائج',exact:true}).click();
  await merchant.getByText(/فكّر في مشاركة رابط المتجر/).waitFor();
  await merchant.getByRole('button',{name:'آخر 30 يومًا',exact:true}).click();
  await merchant.getByText(/تعذرت قراءة مؤشرات المتجر/).waitFor();
  await merchant.getByText(/راجع أسباب الاسترداد/).waitFor();
  assert.equal(await merchant.getByText(/فكّر في مشاركة رابط المتجر/).count(),0);
  await merchant.unroute(stockRoute);
  await merchant.unroute(reportRoute);
  await merchant.getByRole('button',{name:'الحملات',exact:true}).click();
  console.log('PASS live merchant creation, operator featuring, customer discovery, results, pause, valid coupon, resume and platform withdrawal');
  if(fixture){
   const bannerTitle='لافتة اختبار '+code;
   const bannerEndpoint=origin('operator')+'/operator/content/banners';
   await operator.route(bannerEndpoint,r=>r.fulfill({status:503,json:{code:'unavailable'}}),{times:1});
   await openOperatorSection(operator,'لافتات الواجهة');
   await operator.getByText('تعذّر تحميل لافتات الواجهة.',{exact:true}).waitFor();
   await operator.getByRole('button',{name:'تحديث',exact:true}).click();
   await operator.getByLabel('عنوان اللافتة',{exact:true}).fill(bannerTitle);
   await operator.getByLabel('وصف مختصر',{exact:true}).fill('وصف اختبار');
   await operator.getByLabel('نص الزر',{exact:true}).fill('زيارة المتجر');
   await operator.getByLabel('الوجهة',{exact:true}).click();
   await operator.getByText('متجر محدد',{exact:true}).click();
   await operator.getByLabel('رقم المتجر',{exact:true}).fill(String(store.id));
   await operator.getByRole('button',{name:'إنشاء اللافتة',exact:true}).click();
   const banner=operator.getByRole('row').filter({has:operator.getByText(bannerTitle,{exact:true})});
   await banner.getByText('مسودة',{exact:true}).waitFor();
   const publicBanners=async()=> (await customer.request.get(origin('customer')+'/content/banners')).json();
   assert.ok(!(await publicBanners()).some(v=>v.title===bannerTitle));
   await banner.getByRole('button',{name:'تعديل',exact:true}).click();
   const dialog=operator.getByRole('dialog');
   await dialog.getByLabel('وصف مختصر',{exact:true}).fill('وصف معدل');
   await dialog.getByRole('button',{name:'حفظ التعديلات',exact:true}).click();
   await banner.getByText('وصف معدل',{exact:true}).waitFor();
   await dialog.waitFor({state:'hidden'});
   const neighborTitle='لافتة مجاورة '+code;
   const neighborResponse=await operator.request.post(bannerEndpoint,{headers:{Origin:origin('operator')},data:{
    title:neighborTitle,subtitle:'',ctaLabel:'',targetRoute:'browse',tone:'highlight',status:'draft',sortOrder:100,
   }});
   assert.equal(neighborResponse.status(),201);
   await operator.reload();
   await openOperatorSection(operator,'لافتات الواجهة');
   await operator.getByText(neighborTitle,{exact:true}).waitFor();
   const move=async(label)=>{
    const pending=operator.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname.endsWith('/move'));
    await banner.getByRole('button',{name:label+bannerTitle,exact:true}).click();
    const response=await pending;assert.equal(response.status(),200);
    return response.json();
   };
   const moved=await move('تقديم اللافتة ');
   assert.ok(moved.findIndex(v=>v.title===bannerTitle)<moved.findIndex(v=>v.title===neighborTitle));
   const restored=await move('تأخير اللافتة ');
   assert.ok(restored.findIndex(v=>v.title===bannerTitle)>restored.findIndex(v=>v.title===neighborTitle));
   const draftImageRow=(await (await operator.request.get(bannerEndpoint)).json()).find(v=>v.title===bannerTitle);
   const draftImagePath=`${bannerEndpoint}/${draftImageRow.id}/image`;
   const invalidImage={revision:draftImageRow.revision,base64:'AAAA',alt:'وصف',rightsReference:'synthetic fixture',rightsConfirmed:true};
   assert.equal((await customer.request.get(draftImagePath)).status(),401);
   assert.equal((await operator.request.put(draftImagePath,{headers:{Origin:origin('operator')},data:invalidImage})).status(),400);
   await banner.getByRole('button',{name:'صورة اللافتة',exact:true}).click();
   const imageEditor=operator.getByRole('dialog',{name:/صورة اللافتة/});
   await imageEditor.locator('input[type=file]').setInputFiles({name:'banner.png',mimeType:'image/png',buffer:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAACAAAAAQCAIAAAD4YuoOAAAAHUlEQVR4nGNQ6ImiKWIYtWDUglELRi0YtWAoWAAATxwMH2Cj2+AAAAAASUVORK5CYII=','base64')});
   await imageEditor.getByLabel('وصف الصورة لقراء الشاشة').fill('صورة اختبارية للافتة');
   await imageEditor.getByLabel('مرجع حق الاستخدام').fill('synthetic fixture');
   await imageEditor.getByRole('checkbox').check();
   await imageEditor.getByRole('button',{name:'حفظ الصورة'}).click();
   await imageEditor.waitFor({state:'hidden'});
   const imageBanner=(await (await operator.request.get(bannerEndpoint)).json()).find(v=>v.title===bannerTitle);
   assert.ok(imageBanner.image.digest);
   const imagePath=origin('customer')+'/content/banners/'+imageBanner.id+'/images/'+imageBanner.image.digest;
   assert.equal((await customer.request.get(imagePath)).status(),404);
   const privateImage=await (await operator.request.get(bannerEndpoint+'/'+imageBanner.id+'/image')).json();
   assert.equal(privateImage.rightsReference,'synthetic fixture');
   assert.equal((await operator.request.put(draftImagePath,{headers:{Origin:origin('operator')},
    data:{...invalidImage,revision:imageBanner.revision,base64:privateImage.base64,rightsConfirmed:false}})).status(),400);
   await banner.getByRole('button',{name:'جدولة النشر',exact:true}).click();
   const schedule=operator.getByRole('dialog',{name:'فترة نشر اللافتة'});
   await schedule.getByLabel('بداية النشر').fill('2099-01-01T00:00:00');
   await schedule.getByRole('button',{name:'حفظ الفترة'}).click();
   await schedule.waitFor({state:'hidden'});
   const schedulePath=(await (await operator.request.get(bannerEndpoint)).json()).find(v=>v.title===bannerTitle);
   assert.ok(schedulePath.startsAt);
   const windowPath=bannerEndpoint+'/'+schedulePath.id+'/schedule';
   const windowBody={revision:schedulePath.revision,startsAt:null,endsAt:null};
   assert.equal((await customer.request.patch(windowPath,{data:windowBody})).status(),401);
   assert.equal((await operator.request.patch(windowPath,{headers:{Origin:origin('operator')},data:{...windowBody,revision:1}})).status(),409);
   await banner.getByRole('button',{name:'نشر',exact:true}).click();
   await banner.getByText('منشورة',{exact:true}).waitFor();
   assert.ok(!(await publicBanners()).some(v=>v.id===schedulePath.id));
   await banner.getByRole('button',{name:'جدولة النشر',exact:true}).click();
   await schedule.getByLabel('بداية النشر').fill('');
   await schedule.getByRole('button',{name:'حفظ الفترة',exact:true}).click();
   await schedule.waitFor({state:'hidden'});

   await banner.getByText('منشورة',{exact:true}).waitFor();
   assert.equal((await operator.request.put(draftImagePath,{headers:{Origin:origin('operator')},
    data:{...invalidImage,revision:imageBanner.revision,base64:privateImage.base64}})).status(),409);
   const published=(await publicBanners()).find(v=>v.title===bannerTitle);
   assert.ok(published);assert.equal(published.targetRoute,'store:'+store.id);
   await coverage.checkpoint(customer);await customer.goto(origin('customer'));
   const rail=customer.getByTestId('customer-merchandising-banners');
   await rail.getByText(bannerTitle,{exact:true}).waitFor();
   await rail.getByRole('button',{name:'تكبير صورة اللافتة: صورة اختبارية للافتة'}).click();
   await customer.getByRole('button',{name:'إغلاق الصورة'}).waitFor();
   await customer.keyboard.press('Escape');
   await customer.getByRole('button',{name:'إغلاق الصورة'}).waitFor({state:'hidden'});
   assert.equal((await customer.request.get(imagePath)).status(),200);
   await customer.getByRole('button',{name:'جميع اللافتات المصوّرة',exact:true}).click();
   await customer.getByText('جميع اللافتات المصوّرة',{exact:true}).waitFor();
   await customer.getByText(bannerTitle,{exact:true}).waitFor();
   await customer.getByRole('link',{name:'فتح وجهة اللافتة: '+bannerTitle,exact:true}).click();
   await customer.waitForURL('**/store/'+store.id+'?**');
   await customer.getByRole('button',{name:'العودة إلى اللافتات',exact:true}).click();
   await customer.getByText('جميع اللافتات المصوّرة',{exact:true}).waitFor();
   await customer.getByRole('button',{name:'العودة إلى السوق',exact:true}).click();

   const neighbor=operator.getByRole('row').filter({has:operator.getByText(neighborTitle,{exact:true})});
   await neighbor.getByRole('button',{name:'نشر',exact:true}).click();
   await neighbor.getByText('منشورة',{exact:true}).waitFor();
   await customer.emulateMedia({reducedMotion:'reduce'});
   await customer.reload();
   await rail.getByText(neighborTitle,{exact:true}).waitFor();
   await rail.getByRole('tab',{name:/عرض اللافتة 2 من/}).click();
   await rail.getByText(bannerTitle,{exact:true}).waitFor();
   await rail.getByRole('tab',{name:/عرض اللافتة 1 من/}).click();
   await rail.getByText(neighborTitle,{exact:true}).waitFor();
   const box=await rail.boundingBox();assert.ok(box&&box.width>120);
   const cdp=await customer.context().newCDPSession(customer);
   const y=box.y+20,x=box.x+box.width/2-45;
   await cdp.send('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[{x,y}]});
   await cdp.send('Input.dispatchTouchEvent',{type:'touchMove',touchPoints:[{x:x+45,y}]});
   await cdp.send('Input.dispatchTouchEvent',{type:'touchMove',touchPoints:[{x:x+90,y}]});
   await cdp.send('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]});
   await rail.getByText(bannerTitle,{exact:true}).waitFor();
   await cdp.detach();
   await rail.getByRole('button',{name:'زيارة المتجر',exact:true}).click();
   await customer.waitForURL('**/store/'+store.id);
   await customer.goto(origin('customer'));
   await neighbor.getByRole('button',{name:'أرشفة',exact:true}).click();
   await neighbor.getByText('مؤرشفة',{exact:true}).waitFor();
   await banner.getByRole('button',{name:'أرشفة',exact:true}).click();
   await banner.getByText('مؤرشفة',{exact:true}).waitFor();
   assert.ok(!(await publicBanners()).some(v=>v.id===published.id));
   assert.equal((await customer.request.get(imagePath)).status(),404);
   await banner.getByRole('button',{name:'إعادة لمسودة',exact:true}).click();
   await banner.getByText('مسودة',{exact:true}).waitFor();
   console.log('PASS Operator draft, retry, edit, reorder, publication, public Customer readback, archive and draft restoration');
  }
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
})().catch(e=>{console.error(e);process.exitCode=1});
