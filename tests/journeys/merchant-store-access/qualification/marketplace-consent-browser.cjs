const assert=require('node:assert/strict');
const fs=require('node:fs');
const {launchBrowser}=require('../../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../../_shared/operator-navigation.cjs');
const {openMerchantSettings}=require('../../_shared/merchant-navigation.cjs');
const {BrowserCoverage}=require('../../_shared/browser-coverage.cjs');
(async()=>{
 const [url,merchantLogin,id,name,operatorLogin,secondId,customerLogin,itemId,areaId,campaignId]=JSON.parse(fs.readFileSync(0,'utf8'));
 const browser=await launchBrowser(),coverage=new BrowserCoverage();
 try{
  const merchant=await browser.newPage({viewport:{width:1100,height:850}});
  await serveFixtureRole(merchant,url,'merchant');await coverage.start(merchant,'merchant',url);
  await merchant.goto(url);await merchant.getByLabel('البريد الإلكتروني',{exact:true}).fill(merchantLogin[0]);
  await merchant.getByLabel('كلمة المرور',{exact:true}).fill(merchantLogin[1]);
  await merchant.getByText('دخول',{exact:true}).click();
  await openMerchantSettings(merchant,'بيانات المتجر',name);
  const endpoint=url+'/stores/'+id+'/marketplace-consent';
  const response=()=>merchant.waitForResponse(r=>r.url()===endpoint&&r.request().method()==='PUT');
  const toggle=merchant.getByRole('switch',{name:'إظهار متجري في سوق بثواني',exact:true});
  await toggle.waitFor();
  let pending=response();await toggle.click();assert.equal((await pending).status(),200);
  let rows=await (await merchant.request.get(url+'/public/stores')).json();assert.ok(!rows.some(x=>x.id===id));
  assert.equal((await merchant.request.get(url+'/public/stores/'+id)).status(),200);
  const customer=await browser.newPage({viewport:{width:390,height:844}});
  await serveFixtureRole(customer,url,'customer');await coverage.start(customer,'customer',url);
  await customer.goto(`${url}/store/${id}`);
  await customer.getByText(name,{exact:true}).first().waitFor();
  await customer.getByText('المنتجات المتاحة',{exact:true}).waitFor();
  await customer.locator('meta[name=robots][content="noindex,follow"]').waitFor({state:'attached'});
  assert.equal(await customer.locator('link[rel=canonical]').getAttribute('href'),url+'/store/'+id);
  pending=response();await toggle.click();assert.equal((await pending).status(),200);
  rows=await (await merchant.request.get(url+'/public/stores')).json();assert.ok(rows.some(x=>x.id===id));
  await customer.reload();
  await customer.locator('meta[name=robots][content="noindex,follow"]').waitFor({state:'attached'});
  await customer.goto(url+'/?account=1');
  await customer.getByLabel('البريد الإلكتروني',{exact:true}).fill(customerLogin[0]);
  await customer.getByLabel('كلمة المرور',{exact:true}).fill(customerLogin[1]);
  await customer.getByText('دخول',{exact:true}).click();
  await customer.getByText('تسجيل الخروج',{exact:true}).waitFor();
  await customer.goto(url+'/');
  const card=customer.getByTestId('market-store-'+id);
  await customer.getByText('لافتة المتجر التجريبية',{exact:true}).waitFor();
  await card.getByRole('button',{name:'تصفّح المتجر',exact:true}).click();
  await customer.waitForURL('**/store/'+id);
  const offer=customer.getByTestId('market-offer-'+itemId);
  await offer.getByText('2.50 YER',{exact:true}).waitFor();
  pending=response();await toggle.click();assert.equal((await pending).status(),200);
  await customer.goto(url+'/');
  await customer.locator('link[rel=canonical]').waitFor({state:'detached'});
  await card.waitFor({state:'hidden'});
  await customer.getByText('لافتة المتجر التجريبية',{exact:true}).waitFor({state:'hidden'});
  await customer.goto(url+'/store/'+id);
  await customer.locator('meta[name=robots][content="noindex,follow"]').waitFor({state:'attached'});
  await offer.getByRole('button',{name:/^إضافة /}).click();
  const checkout=customer.waitForResponse(r=>r.url()===url+'/orders'&&r.request().method()==='POST');
  await customer.getByRole('button',{name:'تأكيد الطلب',exact:true}).click();
  const result=await checkout;assert.equal(result.status(),200);
  const order=await result.json();assert.equal(order.storeId,id);assert.equal(order.totalMinor,250);
  await customer.getByRole('button',{name:'طلباتي',exact:true}).click();
  await customer.getByText('طلب رقم '+order.id,{exact:true}).waitFor();
  pending=response();await toggle.click();assert.equal((await pending).status(),200);
  const operator=await browser.newPage({viewport:{width:1200,height:850}});
  await serveFixtureRole(operator,url,'operator');await coverage.start(operator,'operator',url);
  await operator.goto(url);await operator.getByLabel('البريد الإلكتروني',{exact:true}).fill(operatorLogin[0]);
  await operator.getByLabel('كلمة المرور',{exact:true}).fill(operatorLogin[1]);
  await operator.getByText('دخول',{exact:true}).click();
  await openOperatorSection(operator,'اعتماد المتاجر');
  const row=operator.getByRole('row').filter({has:operator.getByText('متجر مراجعة السوق',{exact:true})});
  await row.getByRole('button',{name:'اعتماد ونشر',exact:true}).click();
  await row.waitFor({state:'detached'});
  rows=await (await merchant.request.get(url+'/public/stores')).json();assert.ok(rows.some(x=>x.id===secondId));
  const availability=url+'/stores/'+id+'/availability?includeServiceAreas=true&includeDeliverySources=true';
  const headers={Origin:url,'Content-Type':'application/json'};
  const savedResponse=await merchant.request.get(availability,{headers});
  assert.equal(savedResponse.status(),200,'read Merchant availability');
  const saved=await savedResponse.json();
  const weekday=new Intl.DateTimeFormat('en-US',{timeZone:'Asia/Aden',weekday:'short'}).format(new Date());
  const day=['Sun','Mon','Tue','Wed','Thu','Fri','Sat'].indexOf(weekday);
  assert.ok(day>=0);
  const hours=Array.from({length:7},()=>[]);
  hours[(day+2)%7]=[{opensAt:'12:00',closesAt:'13:00'}];
  const update=async(current,scheduleEnabled,weeklyHours)=>merchant.request.put(availability,{headers,data:{
   acceptingOrders:current.acceptingOrders,pauseReason:current.pauseReason,
   pickupEnabled:current.pickupEnabled,deliveryEnabled:current.deliveryEnabled,
   revision:current.revision,scheduleEnabled,weeklyHours,
  }});
  const changed=await update(saved,true,hours);assert.equal(changed.status(),200,'save Merchant schedule');
  const closed=await changed.json();
  try{
   const detail=await (await customer.request.get(url+'/public/stores/'+id)).json();
   assert.ok(Date.parse(detail.nextOpeningAt)>Date.now());
   await customer.goto(url+'/store/'+id);
   await customer.getByText(/^الفتح المتوقع /).waitFor();
   await customer.getByTestId('market-offer-'+itemId).getByRole('button',{name:/^إضافة /}).click();
   await customer.getByText(/^الفتح المتوقع /).nth(1).waitFor();
   assert.ok(await customer.getByRole('button',{name:'تأكيد الطلب',exact:true}).isDisabled());
  }finally{
   const restored=await update(closed,saved.scheduleEnabled,saved.weeklyHours);
   assert.equal(restored.status(),200);
  }
  // The schedule was restored through the API. Reload the editor's revision.
  await merchant.reload();
  await openMerchantSettings(merchant,'ساعات العمل',name);
  await merchant.getByRole('button',{name:'تطبيق ساعات العمل',exact:true}).click();
  const preview=merchant.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+id+'/schedule-preview'&&r.request().method()==='POST');
  await merchant.getByRole('button',{name:'معاينة الجدول',exact:true}).click();
  const previewResponse=await preview;assert.equal(previewResponse.status(),200);
  await merchant.getByText('الجدول المقترح مغلق في هذا الوقت.',{exact:true}).waitFor();
  const after=await (await merchant.request.get(availability,{headers})).json();
  assert.equal(after.scheduleEnabled,saved.scheduleEnabled);
  await openMerchantSettings(merchant,'التوصيل والمناطق',name);
  await merchant.getByRole('button',{name:'مدينة معاينة التغطية — منطقة معاينة التغطية',exact:true}).first().click();
  const areaPanel=merchant.getByTestId('store-area-preview');
  await areaPanel.getByRole('button',{name:'مدينة معاينة التغطية — منطقة معاينة التغطية',exact:true}).click();
  const areaPending=merchant.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+id+'/area-preview'&&r.request().method()==='POST');
  await areaPanel.getByRole('button',{name:'معاينة التغطية',exact:true}).click();
  const areaResponse=await areaPending;assert.equal(areaResponse.status(),200);
  const areaResult=await areaResponse.json();assert.equal(areaResult.proposedCovered,true);
  assert.ok(areaResponse.request().postDataJSON().serviceAreaIds.includes(areaId));
  await areaPanel.getByText('التغطية المقترحة متاحة',{exact:true}).waitFor();
  assert.deepEqual((await (await merchant.request.get(availability,{headers})).json()).serviceAreas,after.serviceAreas);
  await openMerchantSettings(merchant,'الفروع',name);
  await merchant.getByRole('button',{name:'عرض الفروع',exact:true}).click();
  await merchant.getByRole('button',{name:'إضافة فرع',exact:true}).click();
  await merchant.getByLabel('اسم الفرع',{exact:true}).fill('فرع المعاينة');
  await merchant.getByLabel('عنوان الفرع',{exact:true}).fill('شارع المعاينة');
  await merchant.getByRole('button',{name:'مدينة معاينة التغطية — منطقة معاينة التغطية',exact:true}).click();
  await merchant.getByRole('button',{name:'تفعيل الفرع في السجل',exact:true}).click();
  await merchant.getByRole('button',{name:'إتاحة العنوان للعملاء للاستلام',exact:true}).click();
  const branchPending=merchant.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+id+'/branch-pickup-preview'&&r.request().method()==='POST');
  await merchant.getByRole('button',{name:'معاينة ظهور الفرع',exact:true}).click();
  const branchResponse=await branchPending;assert.equal(branchResponse.status(),200);
  assert.equal((await branchResponse.json()).proposedListed,true);
  await merchant.getByText('الظهور المقترح متاح',{exact:true}).waitFor();
  assert.deepEqual(await (await merchant.request.get(url+'/stores/'+id+'/branches',{headers})).json(),[]);
  const fulfillment=customer.getByTestId('store-fulfillment');
  await customer.goto(url+'/store/'+id);
  await fulfillment.getByText('الاستلام من المتجر مفعّل',{exact:true}).waitFor();
  await fulfillment.getByText('لا توجد مناطق توصيل نشطة لهذا المتجر حاليًا',{exact:true}).waitFor();
  const original=await (await merchant.request.get(availability,{headers})).json();
  const methods=current=>({acceptingOrders:current.acceptingOrders,pauseReason:current.pauseReason,
   pickupEnabled:current.pickupEnabled,deliveryEnabled:current.deliveryEnabled,revision:current.revision});
  const configured=await merchant.request.put(availability,{headers,data:{...methods(original),
   serviceAreaIds:[areaId],storeDeliveryEnabled:true,platformDeliveryEnabled:false}});
  assert.equal(configured.status(),200);
  const configuredValue=await configured.json();
  try{
   await customer.goto(url+'/store/'+id);
   await fulfillment.getByText('التوصيل مفعّل للمناطق المحددة',{exact:true}).waitFor();
   await fulfillment.getByText('جهة التوصيل كابتن المتجر',{exact:true}).waitFor();
   await fulfillment.getByText(/مناطق التوصيل: مدينة معاينة التغطية/).waitFor();
  }finally{
   const restored=await merchant.request.put(availability,{headers,data:{...methods(configuredValue),
    serviceAreaIds:original.serviceAreas.map(a=>a.serviceAreaId),
    storeDeliveryEnabled:original.storeDeliveryEnabled,platformDeliveryEnabled:original.platformDeliveryEnabled}});
   assert.equal(restored.status(),200);
  }
  await customer.goto(url+'/');
  await customer.getByRole('button',{name:'جميع العروض المروّجة',exact:true}).click();
  const campaign=customer.getByTestId('marketing-campaign-'+campaignId);
  await campaign.getByRole('button',{name:'تفاصيل العرض',exact:true}).click();
  await campaign.getByText('رمز الكوبون VISIBILITY10',{exact:true}).waitFor();
  await campaign.getByText('خصم 10٪',{exact:true}).waitFor();
  await campaign.getByRole('button',{name:'زيارة المتجر',exact:true}).click();
  await customer.getByRole('button',{name:'العودة إلى العروض',exact:true}).click();
  await campaign.getByRole('button',{name:'تفاصيل العرض',exact:true}).waitFor();
  console.log('PASS Merchant visibility switch, direct Customer readback and Operator publication');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
})().catch(e=>{console.error(e.message);process.exitCode=1});
