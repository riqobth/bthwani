const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

async function verify(){
 const [url,[email,password],attentionOrderId,attentionStoreId]=JSON.parse(readFileSync(0,'utf8'));
 const origin=new URL(url);
 assert.equal(origin.protocol,'http:');
 assert.ok(['operator.localhost','127.0.0.1'].includes(origin.hostname)&&origin.port);
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:1280,height:800}});
  if(process.env.BTHWANI_WORKTREE){
   const root=path.resolve(process.env.BTHWANI_WORKTREE,'apps/operator/dist');
   await page.route(url+'/**',r=>{
    const name=new URL(r.request().url()).pathname;
    if(name==='/')return r.fulfill({path:path.join(root,'index.html')});
    if(name.startsWith('/assets/')){
     const file=path.resolve(root,'.'+name);assert.ok(file.startsWith(root+path.sep));return r.fulfill({path:file});
    }
    return r.continue();
   });
  }
  const attentionRoute='**/operator/orders/expired-offer-attention';
  const monitorDetail=url=>url.pathname==='/operator/orders/monitor'&&url.searchParams.get('orderId')===String(attentionOrderId);
  await page.route(monitorDetail,r=>r.fulfill({json:{items:[{id:attentionOrderId,storeId:attentionStoreId,
   storeName:'متجر التنبيه',status:'ready',currency:'YER',totalMinor:500,revision:'3',
   createdAt:'2026-12-20T10:00:00Z',handoverMethod:'delivery',deliveryStage:'expired'}],more:false}}));
  let attentionReads=0;
  await page.route(attentionRoute,r=>{
   attentionReads++;
   return r.fulfill({json:{asOf:'2026-12-25T12:00:00Z',
    items:[{id:attentionOrderId,storeId:attentionStoreId,storeName:'متجر التنبيه',createdAt:'2026-12-20T10:00:00Z'}],more:false}});
  });
  await coverage.start(page,'operator',url);
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByRole('heading',{name:'الرئيسية',exact:true}).waitFor();
  const refreshedAttention=page.waitForResponse(r=>new URL(r.url()).pathname==='/operator/orders/expired-offer-attention');
  await page.getByRole('button',{name:'تحديث عروض التوصيل'}).click();
  await refreshedAttention;
  assert.ok(attentionReads>=2);
  await page.getByRole('button',{name:new RegExp('^الطلب #'+attentionOrderId+' · متجر التنبيه')}).click();
  await page.getByText('الطلب #'+attentionOrderId,{exact:true}).waitFor();
  assert.equal(new URL(page.url()).hash.includes('orderId='+attentionOrderId),true);
  await page.unroute(attentionRoute);
  await coverage.checkpoint(page);await page.goBack();
  await page.unroute(monitorDetail);
  await page.getByRole('heading',{name:'الرئيسية',exact:true}).waitFor();
  await openOperatorSection(page,'متابعة الطلبات');
  await page.getByText('قائمة الطلبات',{exact:true}).waitFor();
  const real=await page.evaluate(async()=>{
   const r=await fetch('/operator/orders/monitor');return {status:r.status,body:await r.json()};
  });
  assert.equal(real.status,200);
  assert.ok(Array.isArray(real.body.items));
  for(const row of real.body.items)for(const key of ['customerId','recipientName','deliveryAddress','handoffCode'])assert.ok(!(key in row));
  const rows=Array.from({length:21},(_,i)=>({id:98021-i,storeId:71,storeName:'متجر المتابعة',
   status:i===0?'completed':'ready',currency:'YER',totalMinor:500,revision:'3',createdAt:'2026-12-20T10:00:00Z',
   handoverMethod:'delivery',deliverySource:'bthwani',deliveryStage:'assigned',captainId:91,paymentStatus:'held'}));
  let refreshFailure=false,delayRefresh=false,releaseRefresh,refreshStarted;
  const route='**/operator/orders/monitor*';
  await page.route(route,async r=>{
   const q=new URL(r.request().url()).searchParams;
   if(refreshFailure&&q.get('orderId')==='98021')return r.fulfill({status:503});
   if(delayRefresh&&q.get('orderId')==='98021'){
    delayRefresh=false;
    await new Promise(resolve=>{releaseRefresh=resolve;refreshStarted()});
    return r.fulfill({json:{items:[{...rows[0],paymentStatus:'settled'}],more:false}});
   }
   let filtered=rows.filter(x=>(!q.has('before')||x.id<Number(q.get('before')))&&
    (!q.has('orderId')||x.id===Number(q.get('orderId')))&&(!q.has('storeId')||x.storeId===Number(q.get('storeId')))&&
    (!q.has('status')||x.status===q.get('status'))&&(!q.has('stage')||q.get('stage')==='all'||x.deliveryStage===q.get('stage')));
   return r.fulfill({json:{items:filtered.slice(0,20),more:filtered.length>20}});
  });
  for(const [label,status,stage] of [
   ['بانتظار قبول المتجر','pending',null],['جاهزة دون كابتن','ready','unassigned'],['عروض توصيل منتهية','ready','expired'],
  ]){
   const read=page.waitForResponse(r=>{const u=new URL(r.url());return u.pathname==='/operator/orders/monitor'&&u.searchParams.get('status')===status&&u.searchParams.get('stage')===stage});
   await page.getByRole('button',{name:label,exact:true}).click();
   await read;
   assert.equal(await page.getByRole('button',{name:label,exact:true}).getAttribute('aria-pressed'),'true');
  }
  await page.getByRole('button',{name:'مسح المرشحات'}).click();
  await page.getByRole('button',{name:'تحديث',exact:true}).click();
  await page.getByText('#98021',{exact:true}).waitFor();
  await page.getByRole('button',{name:'التالي',exact:true}).click();
  await page.getByText('#98001',{exact:true}).waitFor();
  await page.getByRole('button',{name:'السابق',exact:true}).click();
  await page.getByText('#98021',{exact:true}).waitFor();
  await page.getByLabel('رقم الطلب',{exact:true}).fill('٩٨٠٢١');
  const filteredRead=page.waitForResponse(r=>new URL(r.url()).pathname==='/operator/orders/monitor'&&new URL(r.url()).searchParams.get('orderId')==='98021');
  await page.getByRole('button',{name:'بحث',exact:true}).click();
  await filteredRead;
  await page.route('**/public/stores/71/rating',r=>r.fulfill({json:{storeId:71,count:5,total:23,counts:[0,0,0,2,3]}}));
  const supportCase={id:99001,orderId:98021,subject:'بلاغ صنف ناقص',state:'open',
   createdAt:'2026-12-20T10:00:00Z',latestMessageId:99002,resolution:null};
  let itemsRead='error';
  await page.route('**/operator/orders/98021/items',r=>{
   if(itemsRead==='error')return r.fulfill({status:503});
   if(itemsRead==='denied')return r.fulfill({status:403});
   return r.fulfill({json:{orderId:98021,items:[{itemId:4,title:'ماء الطلب',unit:'زجاجة',unitPriceMinor:25,quantity:2,lineTotalMinor:50}]}});
  });
  let supportRead='denied';
  await page.route(/\/operator\/support\/cases\?/,r=>{
   if(!new URL(r.request().url()).searchParams.has('orderId'))return r.continue();
   assert.equal(new URL(r.request().url()).searchParams.get('orderId'),'98021');
   if(supportRead==='denied')return r.fulfill({status:404});
   if(supportRead==='error')return r.fulfill({status:503});
   return r.fulfill({json:{items:[supportCase],more:false}});
  });
  let caseRead='foreign';
  await page.route('**/operator/support/cases/99001',r=>r.fulfill({json:{
   case:caseRead==='foreign'?{...supportCase,orderId:98020}:supportCase,
   items:[{id:99002,role:'customer',body:'الصنف غير موجود',createdAt:'2026-12-20T10:00:00Z'}],more:false
  }}));
  await page.getByRole('row').filter({hasText:'#98021'}).getByRole('button',{name:'التفاصيل'}).click();
  await page.getByText('محجوز',{exact:true}).waitFor();
  const itemsRegion=page.getByRole('region',{name:'أصناف الطلب'});
  await itemsRegion.getByText('تعذر تحميل أصناف الطلب.').waitFor();
  itemsRead='denied';
  await itemsRegion.getByRole('button',{name:'إعادة المحاولة'}).click();
  await itemsRegion.getByText('لا تتوفر صلاحية قراءة أصناف الطلب.').waitFor();
  itemsRead='ready';
  await page.locator('.ant-drawer-open .ant-drawer-close').last().click();
  await page.getByRole('row').filter({hasText:'#98021'}).getByRole('button',{name:'التفاصيل'}).click();
  await itemsRegion.getByText('ماء الطلب',{exact:true}).waitFor();
  const refreshDetails=page.getByRole('button',{name:'تحديث تفاصيل الطلب'});
  refreshFailure=true;
  await refreshDetails.click();
  await page.getByText('تعذر تحديث الطلب. المعروض من القراءة السابقة.').waitFor();
  assert.equal(await page.getByRole('button',{name:'عرض حساب الكابتن'}).count(),0);
  refreshFailure=false;rows[0].paymentStatus='settled';
  await refreshDetails.click();
  await page.getByText('تمت التسوية',{exact:true}).waitFor();
  rows[0].paymentStatus='held';
  await refreshDetails.click();
  await page.getByText('محجوز',{exact:true}).waitFor();
  await page.locator('.ant-drawer-open .ant-drawer-close').last().click();
  await page.getByRole('row').filter({hasText:'#98021'}).getByRole('button',{name:'التفاصيل'}).click();
  await page.getByText('محجوز',{exact:true}).waitFor();


  const started=new Promise(resolve=>{refreshStarted=resolve});
  delayRefresh=true;
  await refreshDetails.click();
  await started;
  await page.locator('.ant-drawer-open .ant-drawer-close').last().click();
  await page.getByRole('row').filter({hasText:'#98021'}).getByRole('button',{name:'التفاصيل'}).click();
  await page.getByText('محجوز',{exact:true}).waitFor();
  const staleResponse=page.waitForResponse(r=>new URL(r.url()).pathname==='/operator/orders/monitor');
  releaseRefresh();
  await (await staleResponse).finished();
  await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
  assert.equal(await page.getByText('تمت التسوية',{exact:true}).count(),0);
  await page.getByText('تقييم المتجر الحالي',{exact:true}).waitFor();
  await page.getByText(/من 5 · 5 تقييم/).waitFor();
  let captainReadFails=false;
  let captainActive=true,captainWrites=0;
  await page.route('**/operator/captains',r=>captainReadFails?r.fulfill({status:503}):r.fulfill({json:[
   {personId:91,active:captainActive},{personId:92,active:false}
  ]}));
  await page.route('**/operator/captains/91',r=>{
   assert.equal(r.request().method(),'PUT');
   captainWrites++;captainActive=false;
   return r.abort('failed');
  });
  await page.getByRole('button',{name:'عرض حساب الكابتن'}).click();
  assert.match(page.url(),/captains\?personId=91/);
  await page.getByText('حساب الكابتن #91',{exact:true}).waitFor();
  await page.getByRole('row').filter({hasText:'91'}).getByRole('button',{name:'إيقاف'}).waitFor();
  assert.equal(await page.getByRole('row').filter({hasText:'92'}).count(),0);
  captainReadFails=true;
  await page.getByRole('button',{name:'تحديث الكباتن'}).click();
  await page.getByText('قائمة الكباتن غير متاحة.').waitFor();
  assert.equal(await page.getByRole('button',{name:'إيقاف',exact:true}).count(),0);
  captainReadFails=false;
  await page.getByRole('button',{name:'تحديث الكباتن'}).click();
  await page.getByRole('row').filter({hasText:'91'}).getByRole('button',{name:'إيقاف'}).waitFor();
  await page.getByRole('row').filter({hasText:'91'}).getByRole('button',{name:'إيقاف'}).click();
  await page.getByText('لم تتأكد نتيجة التحديث. راجع حالة الكابتن الحالية قبل إعادة المحاولة.').waitFor();
  await page.getByRole('row').filter({hasText:'91'}).getByRole('button',{name:'تفعيل'}).waitFor();
  assert.equal(captainWrites,1);
  await coverage.checkpoint(page);await page.goBack();
  await page.getByRole('row').filter({hasText:'#98021'}).getByRole('button',{name:'التفاصيل'}).click();
  await page.getByText('لا تتوفر صلاحية قراءة حالات الدعم.').waitFor();
  supportRead='error';
  await page.locator('.ant-drawer-open .ant-drawer-close').last().click();
  await page.getByRole('row').filter({hasText:'#98021'}).getByRole('button',{name:'التفاصيل'}).click();
  await page.getByText('تعذر تحميل حالات الدعم.').waitFor();
  supportRead='ready';
  await page.getByRole('region',{name:'حالات دعم الطلب'}).getByRole('button',{name:'إعادة المحاولة'}).click();
  await page.getByRole('button',{name:/بلاغ صنف ناقص/}).click();
  const supportRegion=page.getByRole('region',{name:'حالات دعم الطلب'});
  await supportRegion.getByText('تعذر تحميل رسائل الحالة.').waitFor();
  assert.equal(await supportRegion.getByText('الصنف غير موجود').count(),0);
  caseRead='ready';
  await supportRegion.getByRole('button',{name:'إعادة المحاولة'}).click();
  await supportRegion.getByText('الصنف غير موجود').waitFor();
  await supportRegion.getByRole('button',{name:'فتح حالة الدعم'}).click();
  assert.match(page.url(),/support\/99001/);
  await page.getByText('بلاغ صنف ناقص · طلب 98021',{exact:true}).waitFor();
  await page.getByLabel('الرد',{exact:true}).fill('رد قيد الكتابة');
  assert.equal(await page.getByRole('button',{name:'عرض الطلب #98021'}).isDisabled(),true);
  await page.getByLabel('الرد',{exact:true}).fill('');
  await page.getByRole('button',{name:'عرض الطلب #98021'}).click();
  await page.getByText('الطلب #98021',{exact:true}).waitFor();
  assert.match(page.url(),/order-monitor\?orderId=98021&open=1/);
  await coverage.checkpoint(page);await page.goBack();
  await page.getByText('بلاغ صنف ناقص · طلب 98021',{exact:true}).waitFor();
  await coverage.checkpoint(page);await page.goBack();
  await page.getByRole('row').filter({hasText:'#98021'}).getByRole('button',{name:'التفاصيل'}).click();
  await page.route('**/operator/orders/unsettled',r=>r.fulfill({json:[
   {orderId:98021,storeId:71,currency:'YER',totalMinor:500,commissionBps:500}
  ]}));
  await page.getByRole('button',{name:'مراجعة تسوية الطلب'}).click();
  assert.match(page.url(),/ledger\?orderId=98021/);
  await page.getByRole('button',{name:'تسوية الطلب',exact:true}).waitFor();
  assert.equal(await page.getByLabel('البحث في طلبات التسوية المحمّلة').inputValue(),'98021');
  await coverage.checkpoint(page);await page.goBack();
  await page.getByRole('row').filter({hasText:'#98021'}).getByRole('button',{name:'التفاصيل'}).click();
  await page.getByRole('button',{name:'عرض متابعة التوصيل'}).click();
  await page.getByText('سجل التوصيل',{exact:true}).waitFor();
  assert.match(page.url(),/orderId=98021/);
  const dispatch=page.getByRole('tabpanel',{name:'متابعة التوصيل'});
  await dispatch.getByText('#98021',{exact:true}).waitFor();
  await page.locator('.ant-drawer-open .ant-drawer-close').last().click();
  const refresh=dispatch.getByRole('button',{name:'تحديث',exact:true});
  await dispatch.locator('button[aria-label="تحديث"][aria-busy="false"]').waitFor();
  await page.unroute(route);
  await page.route(route,r=>r.fulfill({status:503}));
  assert.equal(await dispatch.getByRole('button',{name:'تحديث تصعيدات الوصول',exact:true}).count(),1);
  assert.equal(await refresh.count(),1,'dispatch refresh must have its own accessible name');
  await Promise.all([
   page.waitForResponse(r=>new URL(r.url()).pathname==='/operator/orders/monitor'&&r.status()===503),
   refresh.click(),
  ]);
  await dispatch.getByText('تعذر تحميل متابعة الطلبات.',{exact:true}).waitFor();
  await page.unroute(route);
  await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
  await page.getByText('سجل التوصيل',{exact:true}).waitFor();
  console.log('Operator order and dispatch monitoring passed.');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error(e);process.exitCode=1});
