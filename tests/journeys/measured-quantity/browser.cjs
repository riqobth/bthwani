const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');

async function verify(){
 const [origin,merchant,customer,store,variant,storeName]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 let stage='login';
 const pages=[];
 const button=(page,name)=>page.getByRole('button',{name,exact:true});
 async function login(role,credentials){
  const page=await browser.newPage({viewport:role==='customer'?{width:390,height:844}:{width:1200,height:850}});
  pages.push(page);
  page.setDefaultTimeout(15000);
  await serveFixtureRole(page,origin,role);
  await coverage.start(page,role,origin);
  await page.goto(origin+(role==='customer'?'/?account=1':'/'));
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
  await button(page,'دخول').click();
  await button(page,role==='customer'?'تسجيل الخروج':'نظرة عامة').waitFor();
  return page;
 }
 try{
  const m=await login('merchant',merchant);
  stage='create measured offer with lost reply';
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await button(m,'عروض القياس المتغير').click();
  await button(m,'إضافة عرض بالقياس المتغير').click();
  await m.getByLabel('اسم المنتج أو الباركود',{exact:true}).fill('أرز واجهة القياس');
  await button(m,'بحث عن منتج مشترك').click();
  await m.getByRole('button',{name:/أرز واجهة القياس.*Bulk/}).click();
  await m.getByLabel('الرصيد الأولي (كغ)',{exact:true}).fill('2');
  await m.getByLabel('السعر لكل 1 كغ بالوحدة النقدية الصغرى',{exact:true}).fill('2500');
  let first,created;
  const createPath=origin+'/stores/'+store+'/variable-offers';
  await m.route(createPath,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   first=route.request().postDataJSON();
   const response=await route.fetch();
   assert.equal(response.status(),200);
   created=await response.json();
   assert.equal(created.variantId,variant);
   await route.abort('failed');
  });
  await button(m,'حفظ عرض القياس').click();
  await m.getByText('لم تتأكد النتيجة. أعد تأكيد العملية نفسها.').waitFor();
  assert.ok(created);
  await m.unroute(createPath);
  stage='recover exact merchant creation after reload';
  await coverage.checkpoint(m);await m.reload();
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByText('مراجعة عملية القياس المحفوظة',{exact:true}).waitFor();
  await m.getByText('الرصيد الأولي 2000 غ',{exact:true}).waitFor();
  let replay;
  await m.route(createPath,async route=>{
   if(route.request().method()==='POST')replay=route.request().postDataJSON();
   await route.continue();
  });
  const replayResponse=m.waitForResponse(r=>r.url()===createPath&&r.request().method()==='POST');
  await button(m,'إعادة تأكيد عملية القياس نفسها').click();
  assert.equal((await replayResponse).status(),200);
  assert.deepEqual(replay,first);
  await m.getByRole('button',{name:/تحرير عرض القياس — أرز واجهة القياس/}).waitFor();
  await m.unroute(createPath);

  stage='review measured stock receipt and recover a lost response';
  await m.getByRole('button',{name:/مخزون القياس — أرز واجهة القياس/}).click();
  await button(m,'إدارة مخزون القياس').click();
  await m.getByText(/المركزي · متاح 2000 غ/).waitFor();
  await m.getByLabel('الكمية بوحدة القياس الأساسية',{exact:true}).fill('100');
  await m.getByLabel('مرجع التسليم',{exact:true}).fill('Browser measured receipt');
  await button(m,'مراجعة حركة المخزون').click();
  const stockPath=origin+'/stores/'+store+'/variable-offers/'+created.itemId+'/stock-commands';
  let stockFirst,stockRetry;
  await m.route(stockPath,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   stockFirst=route.request().postDataJSON();
   const response=await route.fetch();
   assert.equal(response.status(),200);
   await route.abort('failed');
  });
  await button(m,'تأكيد حركة المخزون').click();
  await m.getByText('لم تتأكد النتيجة. أعد تأكيد الحركة نفسها بعد استعادة الوصول.').waitFor();
  await m.unroute(stockPath);
  await coverage.checkpoint(m);await m.reload();
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByText('الكمية · 100 غ',{exact:true}).waitFor();
  await m.getByText('مرجع التسليم · Browser measured receipt',{exact:true}).waitFor();
  await button(m,'إعادة تأكيد حركة المخزون نفسها').waitFor();
  await m.route(stockPath,async route=>{
   if(route.request().method()==='POST')stockRetry=route.request().postDataJSON();
   await route.continue();
  });
  const stockResponse=m.waitForResponse(r=>r.url()===stockPath&&r.request().method()==='POST');
  await button(m,'إعادة تأكيد حركة المخزون نفسها').click();
  assert.equal((await stockResponse).status(),200);
  assert.deepEqual(stockRetry,stockFirst);
  await m.getByText('تم تسجيل حركة المخزون.').waitFor();
  await m.getByText(/المركزي · متاح 2100 غ/).waitFor();
  await m.unroute(stockPath);

  stage='customer review exact physical quantity';
  const c=await login('customer',customer);
  await coverage.checkpoint(c);await c.goto(origin+'/store/'+store);
  stage='measured offer pagination at a full final page';
  const measuredPath=url=>url.pathname==='/public/stores/'+store+'/variable-offers';
  let firstPage;
  await c.route(measuredPath,async route=>{
   const after=Number(new URL(route.request().url()).searchParams.get('after')??0);
   if(!firstPage){
    const response=await route.fetch();
    assert.equal(response.status(),200);
    const items=await response.json();
    assert.ok(items.length>0);
    firstPage=Array.from({length:48},(_,i)=>({...items[0],itemId:items[0].itemId+i}));
   }
   const rows=after===0?firstPage.slice(0,24):after===firstPage[23].itemId?firstPage.slice(24):[];
   await route.fulfill({json:rows});
  });
  await button(c,'المنتجات بالقياس المتغير').click();
  await button(c,'تحميل المزيد').click();
  await button(c,'تحميل المزيد').click();
  await button(c,'تحميل المزيد').waitFor({state:'detached'});
  assert.equal(await c.getByTestId('measured-offers').getByRole('button',{name:/لكل 1 كغ/}).count(),48);
  await c.unroute(measuredPath);
  await button(c,'المنتجات بالقياس المتغير').click();
  await button(c,'المنتجات بالقياس المتغير').click();
  stage='customer review exact physical quantity';
  await c.getByRole('button',{name:/أرز واجهة القياس/}).click();
  const amount=c.getByLabel('المقدار المطلوب (كغ)',{exact:true});
  await amount.fill('0.4');
  await c.getByText('إجمالي الطلب 10.00 YER',{exact:true}).waitFor();
  await amount.fill('0.0001');
  assert.ok(await button(c,'تأكيد طلب القياس والاستلام').isDisabled());
  await amount.fill('0.4');
  const requests=[];
  c.on('request',request=>{if(request.method()!=='GET')requests.push(['request',request.method(),new URL(request.url()).pathname])});
  c.on('requestfailed',request=>requests.push(['failed',new URL(request.url()).pathname,request.failure()?.errorText]));
  c.on('response',response=>{
   const request=response.request(),path=new URL(response.url()).pathname;
   if(request.method()!=='GET'&&path.startsWith('/orders'))requests.push([request.method(),path,response.status()]);
  });
  let order,original;
  await c.route(origin+'/orders',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   original=route.request().postDataJSON();
   const response=await route.fetch();
   requests.push(['order route',response.status()]);
   if(response.status()!==200)return route.fulfill({response});
   order=await response.json();
   assert.equal(order.totalMinor,1000);
   assert.equal(order.items[0].measuredQuantity.requestedBase,400);
   await route.abort('failed');
  });
  stage='lost customer order response and durable recovery';
  await button(c,'تأكيد طلب القياس والاستلام').click();
  // Saving the intent can navigate to the recovery screen before the order
  // response finishes. Wait for the intercepted write.
  for(let n=0;n<200&&!order&&!requests.some(row=>row[0]==='order route'&&row[1]!==200);n++)
   await new Promise(resolve=>setTimeout(resolve,100));
  assert.ok(order,JSON.stringify(requests));
  await c.unroute(origin+'/orders');
  await coverage.checkpoint(c);await c.reload();
  await button(c,'متابعة الحجز السابق').waitFor();
  await c.getByText('400 غ · 10.00 YER',{exact:true}).waitFor();
  await c.getByText('الاستلام من المتجر · متجر القياس · Aden — Street',{exact:true}).waitFor();
  stage='reconcile original customer order';
  const receipt=c.waitForResponse(r=>new URL(r.url()).pathname==='/orders/requests/'+original.requestId&&r.request().method()==='GET');
  await button(c,'متابعة الحجز السابق').click();
  const response=await receipt;
  assert.equal(response.status(),200);
  const restored=await response.json();
  assert.equal(restored.order.id,order.id);
  assert.equal(restored.requestId,original.requestId);
  await button(c,'طلباتي').click();
  await c.getByText('طلب رقم '+order.id,{exact:true}).waitFor();
  await c.getByText(/أرز واجهة القياس.*400 غ/).first().waitFor();
  stage='review current measured terms before choosing a new quantity';
  const card=c.getByTestId('customer-history-order-'+order.id);
  await button(card,'إلغاء الطلب').click();
  await button(card,'تأكيد الإلغاء').click();
  await button(c,'الطلبات السابقة').click();
  await card.getByRole('button',{name:'مراجعة إعادة الطلب',exact:true}).click();
  await c.getByText('مراجعة إعادة الطلب '+order.id,{exact:true}).waitFor();
  await c.getByText(/السعر الحالي لكل 1000/).waitFor();
  const choose=button(c,'تحديد مقدار جديد في المتجر');
  assert.ok(await choose.isEnabled());
  const measuredRead=url=>url.pathname===`/public/stores/${store}/variable-offers`;
  await c.route(measuredRead,route=>route.fulfill({status:503,body:'unavailable'}));
  await button(c,'تحديث توفر المنتجات').click();
  await c.getByText('تعذّر تحديث عرض القياس.',{exact:true}).waitFor();
  assert.equal(await choose.count(),0);
  await c.unroute(measuredRead);
  await c.route(measuredRead,async route=>{
   const response=await route.fetch();
   const rows=await response.json();
   await route.fulfill({response,json:rows.map(row=>row.itemId===created.itemId?{...row,rateMinor:row.rateMinor+1}:row)});
  });
  await button(c,'تحديث توفر المنتجات').click();
  await c.getByText('تغيّر سعر القياس أو العملة. راجع السعر الحالي قبل تحديد مقدار جديد.',{exact:true}).waitFor();
  await choose.waitFor();
  await c.unroute(measuredRead);
  const writes=[];
  const recordWrite=r=>{if(new URL(r.url()).pathname==='/orders'&&r.method()!=='GET')writes.push(r.url())};
  c.on('request',recordWrite);
  await choose.click();
  await c.waitForURL(url=>url.pathname==='/store/'+store&&url.searchParams.get('measuredItem')===String(created.itemId));
  assert.deepEqual(writes,[]);
  c.off('request',recordWrite);
  stage='marketplace measured barcode pagination and return';
  await coverage.checkpoint(c);await c.goto(origin+'/?browse=1&search=1');
  let barcodeRows;
  const barcodePath=url=>url.pathname==='/public/marketplace/variable-offers';
  await c.route(barcodePath,async route=>{
   const after=Number(new URL(route.request().url()).searchParams.get('after')??0);
   if(after!==0)return route.fulfill({json:[]});
   if(!barcodeRows){
    const response=await route.fetch();assert.equal(response.status(),200);
    const rows=await response.json();assert.ok(rows.length>0);
    barcodeRows=Array.from({length:24},(_,i)=>({...rows[0],itemId:rows[0].itemId+i}));
   }
   return route.fulfill({json:barcodeRows});
  });
  await button(c,'البحث بالباركود').click();
  await c.getByLabel('باركود المنتج',{exact:true}).fill('00000000000017');
  await button(c,'البحث عن عروض الباركود').click();
  await button(c,'عروض القياس التالية').click();
  await c.getByText('لا توجد عروض إضافية لهذه الصفحة.',{exact:true}).waitFor();
  await button(c,'صفحة القياس السابقة').click();
  await button(c,'عروض القياس التالية').waitFor();
  await c.unroute(barcodePath);
  console.log(JSON.stringify({itemId:created.itemId,orderId:order.id,recoveryVerified:true}));
 }catch(error){
  const views=await Promise.all(pages.map(page=>page.locator('body').innerText().catch(()=>'')));
  throw new Error(stage+': '+error.message+'\n'+views.map(v=>v.slice(-5000)).join('\n---\n'));
 }
 finally{try{await coverage.finishAll();}finally{await browser.close();}}
}
verify().catch(error=>{console.error(error);process.exitCode=1});
