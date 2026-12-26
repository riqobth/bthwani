const {openMerchantSection,openMerchantSettings}=require('../_shared/merchant-navigation.cjs');
const {verifyBrandFont}=require('../_shared/verify-brand-font.cjs');
const { BrowserCoverage } = require('../_shared/browser-coverage.cjs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { readFileSync } = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const {expect} = require('playwright/test');

async function verify() {
 const [url, customer, captain, merchantLogin, review, storeName, areaLabel, alternateAreaLabel, standbyCaptain] = JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const coverage = new BrowserCoverage();
 const browser = await launchBrowser();
 try {
  const open=async(role,[email,password],customerView='market')=>{
   const page=await browser.newPage({viewport:{width:390,height:844}});
   const root=path.resolve(process.env.BTHWANI_WORKTREE,'apps',role,'dist');
   // Serve the real role bundle at the fixture origin. API and Kratos requests
   // go directly to the running server with separate browser cookie jars.
   await page.route(url+'/**',route=>{
    const pathname=new URL(route.request().url()).pathname;
    if(pathname==='/'||(role==='customer'&&/^\/store\/[0-9]+$/.test(pathname)))return route.fulfill({path:path.join(root,'index.html')});
    if(pathname.startsWith('/_expo/')||pathname.startsWith('/assets/')){
     const file=path.resolve(root,'.'+pathname);
     assert.ok(file.startsWith(root+path.sep));
     return route.fulfill({path:file});
    }
    return route.continue();
   });
   await coverage.start(page, role, url);
   await page.goto(role==='customer'?url+'/?account=1':url);
   await verifyBrandFont(page,role);
   for(const label of ['البريد الإلكتروني','كلمة المرور']){
    assert.equal(await page.getByLabel(label,{exact:true}).count(),1);
    assert.equal(await page.getByText(label,{exact:true}).count(),1);
    assert.equal(await page.getByPlaceholder(label,{exact:true}).count(),0);
   }
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   if(role==='customer'){
    await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
    if(customerView!=='account'){await coverage.checkpoint(page);await page.goto(customerView==='orders'?url+'/?orders=1':url);}
   }
   return page;
  };
  const logoutWorkspace=async(page,role)=>{
   const logout=page.getByRole('button',{name:'تسجيل الخروج',exact:true});
   if(!(await logout.isVisible())){
    if(role==='customer'){await coverage.checkpoint(page);await page.goto(url+'/?account=1');}
    else {
     if(role==='captain')await page.getByRole('button',{name:'المزيد',exact:true}).click();
     await page.getByRole('button',{name:'الحساب',exact:true}).click();
    }
   }
   await logout.click();
   await page.getByRole('button',{name:'دخول',exact:true}).waitFor();
  };
  const openMerchantOrders=async(page)=>{
   await openMerchantSection(page,'الطلبات',storeName);
   await page.getByTestId('merchant-order-lookup').waitFor();
  };
  const merchantOrderRecovery=async(page,order)=>{
   const card=page.getByText(new RegExp('طلب #'+order.id+' —')).locator('..');
   const ordersPath='/stores/'+order.storeId+'/orders';
   const transitionPath=ordersPath+'/'+order.id+'/transition';
   const pagePath=ordersPath+'/page';
   const accept=card.getByRole('button',{name:'قبول الطلب',exact:true});
   const refresh=page.getByRole('button',{name:'تحديث الطلبات والتوصيل',exact:true});
   const empty=page.getByText('لا توجد طلبات لهذا المتجر بعد.',{exact:true});
   const unavailable=page.getByText('تعذّر عرض طلبات المتجر. أعد المحاولة.',{exact:true});
   await accept.waitFor();
   await page.route(u=>u.pathname===pagePath,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
   const failed=page.waitForResponse(r=>new URL(r.url()).pathname===pagePath&&r.status()===503);
   await refresh.click();
   await failed;
   await unavailable.or(empty).waitFor();
   assert.equal(await empty.count(),0,'the failure is not an empty order list');
   assert.equal(await accept.count(),0);
   await refresh.click();
   await accept.waitFor();

   let writes=0,committed;
   const isTransition=u=>u.pathname===transitionPath;
   await page.route(isTransition,async route=>{
    assert.equal(route.request().postDataJSON().action,'accept');
    assert.equal(++writes,1,'a lost response must not replay the Merchant command');
    committed=(await route.fetch()).status();
    await route.abort();
   });
   const lost=page.waitForEvent('requestfailed',{predicate:r=>new URL(r.url()).pathname===transitionPath&&r.method()==='POST'});
   const readback=page.waitForResponse(r=>new URL(r.url()).pathname===ordersPath+'/'+order.id&&r.status()===200);
   await accept.click();
   await lost;
   assert.equal(committed,200);
   const recorded=await (await readback).json();
   assert.equal(recorded.status,'accepted');
   await card.waitFor({state:'detached'});
   await page.getByRole('button',{name:'طلبات قيد التنفيذ',exact:true}).click();
   await card.getByRole('button',{name:'تجهيز الطلب',exact:true}).waitFor();
   assert.equal(writes,1);
   await page.unroute(isTransition);
   console.log('PASS Merchant distinguishes order outage and reads committed acceptance without replay');
  };
  if(process.argv[2]==='arrival-record'){
   const page=await open('captain',captain);
   await page.context().grantPermissions(['geolocation'],{origin:url});
   await page.context().setGeolocation({latitude:15.3,longitude:44.2,accuracy:10});
   const recorded=page.waitForResponse(r=>new URL(r.url()).pathname==='/delivery-arrivals/'+review.id&&r.request().method()==='POST');
   await page.getByRole('button',{name:'تسجيل الوصول',exact:true}).click();
   assert.equal((await recorded).status(),200,'Captain records a qualified arrival using browser geolocation');
   await page.getByText('تم تسجيل الوصول.',{exact:true}).waitFor();
   await coverage.finish(page);
   console.log('PASS Captain records arrival with explicit browser location permission');
   return;
  }
  if(process.argv[2]==='arrival-ack'){
   const page=await open('customer',customer);
   const acknowledge=page.getByRole('button',{name:'أنا قادم',exact:true});
   await acknowledge.waitFor();
   let release,started;
   const gate=new Promise(resolve=>{release=resolve});
   const seen=new Promise(resolve=>{started=resolve});
   await page.route(u=>u.pathname==='/delivery-arrivals/'+review.id&&u.searchParams.get('actor')==='customer',async route=>{
    const response=await route.fetch();started();await gate;return route.fulfill({response});
   });
   try{
    await page.evaluate(()=>{
     Object.defineProperty(document,'visibilityState',{configurable:true,value:'hidden'});
     document.dispatchEvent(new Event('visibilitychange'));
    });
    await acknowledge.waitFor({state:'hidden'});
    await page.evaluate(()=>{
     Object.defineProperty(document,'visibilityState',{configurable:true,value:'visible'});
     document.dispatchEvent(new Event('visibilitychange'));
    });
    await seen;
    assert.equal(await acknowledge.count(),0,'Old arrival must remain hidden until authorization is rechecked');
   }finally{release()}
   await acknowledge.waitFor();
   const acknowledged=page.waitForResponse(r=>new URL(r.url()).pathname==='/delivery-arrivals/'+review.id+'/acknowledge'&&r.request().method()==='POST');
   await acknowledge.click();
   assert.equal((await acknowledged).status(),200,'Customer acknowledges arrival');
   await coverage.finish(page);
   console.log('PASS Customer acknowledges arrival from the in-app notice');
   return;
  }
  if(process.argv[2]==='arrival-views'){
   const customerPage=await open('customer',customer);
   await customerPage.getByText('وصل الكابتن إلى نقطة التسليم.',{exact:true}).waitFor({timeout:20000});
   await customerPage.getByRole('button',{name:'أنا قادم',exact:true}).waitFor();
   const captainPage=await open('captain',captain);
   await captainPage.getByText('تم تسجيل الوصول.',{exact:true}).waitFor({timeout:20000});
   await captainPage.getByText('بانتظار رد العميل',{exact:true}).waitFor();
   await coverage.finish(customerPage);await coverage.finish(captainPage);
   console.log('PASS Customer arrival notice and Captain wait status on real Web applications');
   return;
  }
  if(process.argv[2]==='notification-scope'){
   const page=await open('merchant',merchantLogin);
   const {first,second}=review;
   await openMerchantSection(page,'نظرة عامة',storeName);
   let release,started;
   const hold=new Promise(resolve=>{release=resolve});
   const nextRead=new Promise(resolve=>{started=resolve});
   await page.route(url=>/^\/stores\/[0-9]+\/order-message-(notifications|history)$/.test(url.pathname),async route=>{
    const path=new URL(route.request().url()).pathname;
    if(path.startsWith('/stores/'+second+'/')){
     started();await hold;return route.fulfill({json:{items:[],more:false}});
    }
    if(!path.startsWith('/stores/'+first+'/'))return route.continue();
    const history=path.endsWith('-history');
    return route.fulfill({json:{items:history?
     [{id:1,orderId:9001,sentAt:'2026-01-01T00:00:00Z',read:false}]:
     [{orderId:9001,latestId:1,count:1}],more:false}});
   });
   await page.getByRole('button',{name:'الإشعارات',exact:true}).click();
   const unread=page.getByTestId('order-message-notifications');
   const history=page.getByTestId('order-notification-history');
   await unread.getByRole('button',{name:/طلب رقم 9001/}).waitFor();
   await page.getByRole('button',{name:'سجل إشعارات الرسائل',exact:true}).click();
   await history.getByRole('button',{name:/طلب رقم 9001/}).waitFor();
   await page.getByTestId('merchant-header-menu').getByRole('button',{name:'إغلاق',exact:true}).click();
   await page.getByRole('button',{name:'تغيير المتجر',exact:true}).click();
   await page.getByRole('button',{name:'متجر نطاق آخر',exact:true}).click();
   await page.getByRole('button',{name:'تغيير المتجر',exact:true}).getByText('متجر نطاق آخر',{exact:true}).waitFor();
   await page.getByRole('button',{name:'الإشعارات',exact:true}).click();
   await nextRead;
   assert.equal(await page.getByRole('button',{name:/طلب رقم 9001/}).count(),0);
   await page.getByRole('button',{name:'سجل إشعارات الرسائل',exact:true}).click();
   assert.equal(await history.getByRole('button',{name:/طلب رقم 9001/}).count(),0);
   release();
   await history.getByText('لا توجد إشعارات رسائل في السجل.',{exact:true}).waitFor();
   assert.equal(await page.getByRole('button',{name:/طلب رقم 9001/}).count(),0);
   await coverage.finish(page);
   await page.close();
   console.log('PASS Merchant notification scope hides prior Store data during delayed reads');
   return;
  }
  if(['order-history','order-history-with-conversation'].includes(process.argv[2])){
   const buyer=await open('customer',customer,'orders');
   const [currentId,pastId,otherId,olderId]=review;
   const history=buyer.getByTestId('customer-order-history');
   const row=id=>history.getByText(`طلب رقم ${id}`,{exact:true});
   const filter=(label,pressed)=>history.getByRole('button',{name:label,exact:true,pressed});
   await row(pastId).waitFor();
   const pastCard=history.getByTestId(`customer-history-order-${pastId}`);
   const orderWrites=[];
   buyer.on('request',r=>{if(r.method()!=='GET'&&new URL(r.url()).pathname==='/orders')orderWrites.push(r.url())});
   await pastCard.getByRole('button',{name:'مراجعة إعادة الطلب',exact:true}).click();
   await buyer.getByText(`مراجعة إعادة الطلب ${pastId}`,{exact:true}).waitFor();
   await buyer.getByText(/السابق ·/).first().waitFor();
   await buyer.getByRole('button',{name:'إغلاق المراجعة',exact:true}).waitFor();
   const confirmReview=buyer.getByRole('button',{name:'تأكيد الإضافة إلى السلة',exact:true});
   assert.ok(await confirmReview.isEnabled(),'fixture must have eligible historical items');
   await confirmReview.click();
   await buyer.waitForURL(u=>u.pathname.startsWith('/store/')&&u.searchParams.get('cart')==='1');
   await buyer.getByTestId(/^cart-line-/).first().waitFor();
   await coverage.checkpoint(buyer);
   await buyer.goto(url+'/?orders=1');
   await row(pastId).waitFor();
   console.log('PASS Customer confirms historical items into the current Store cart');
   assert.deepEqual(orderWrites,[],'review must not create an order');
   console.log('PASS Customer reviews historical order without creating an order');
   if(olderId===undefined)await row(currentId).waitFor();
   else assert.equal(await row(currentId).count(),0);
   if(otherId!==null)assert.equal(await row(otherId).count(),0);
   await filter('قيد التنفيذ',false).click();
   assert.equal(await row(pastId).count(),0);
   await row(currentId).waitFor();
   await filter('الطلبات السابقة',false).click();
   assert.equal(await row(currentId).count(),0);
   await row(pastId).waitFor();

   if(olderId!==undefined){
    const related=new Set(['/orders','/wallet','/orders/checkout-attempts','/customer/addresses']);
    const sideReads=[];
    buyer.on('request',r=>{if(r.method()==='GET'&&related.has(new URL(r.url()).pathname))sideReads.push(r.url())});
    await history.getByRole('button',{name:'عرض طلبات أقدم',exact:true}).click();
    await row(olderId).waitFor();
    assert.equal(await row(pastId).count(),0);
    await history.getByTestId(`customer-history-order-${olderId}`).getByRole('button',{name:'عرض إيصال الطلب',exact:true}).click();
    await buyer.getByTestId('customer-order-receipt').getByText(`طلب رقم ${olderId}`,{exact:true}).waitFor();
    await buyer.getByRole('button',{name:'العودة إلى طلباتي',exact:true}).click();
    await row(olderId).waitFor();
    // Returning from a receipt also revalidates the account and its history.
    sideReads.length=0;
    await history.getByRole('button',{name:'الصفحة الأحدث',exact:true}).click();
    await row(pastId).waitFor();
    assert.equal(await row(olderId).count(),0);
    assert.deepEqual(sideReads,[],'paging must not reread unrelated account data or the legacy full list');
   }
   const ordersPage=u=>u.pathname==='/orders/page';

   const failRead=route=>route.fulfill({status:503,json:{error:'unavailable'}});
   await buyer.route(ordersPage,failRead);
   const refresh=buyer.getByRole('button',{name:'تحديث الآن',exact:true});
   await refresh.click();
   await buyer.getByText(/تعذرت قراءة الطلبات/).waitFor();
   assert.equal(await row(pastId).count(),0);
   assert.equal(await buyer.getByText('لا توجد طلبات بعد.',{exact:true}).count(),0);
   await buyer.unroute(ordersPage,failRead);
   await refresh.click();
   await filter('الطلبات السابقة',true).waitFor();
   await row(pastId).waitFor();
   assert.equal(await row(currentId).count(),0);

   const lookup=history.getByTestId('customer-order-lookup');
   const number=lookup.getByLabel('رقم الطلب',{exact:true});
   const search=lookup.getByRole('button',{name:'البحث عن إيصال الطلب',exact:true});
   await number.fill('1e3');
   assert.ok(await search.isDisabled());
   await number.fill(String(currentId).replace(/[0-9]/g,n=>'٠١٢٣٤٥٦٧٨٩'[Number(n)]));
   await search.click();
   await buyer.waitForURL(u=>u.searchParams.get('order')===String(currentId));
   await buyer.getByTestId('customer-order-receipt').getByText(`طلب رقم ${currentId}`,{exact:true}).waitFor();
   await buyer.getByRole('button',{name:'العودة إلى طلباتي',exact:true}).click();
   await history.getByTestId('customer-order-lookup').waitFor();
   await filter('الطلبات السابقة',true).waitFor();
   if(otherId!==null){
    await number.fill(String(otherId));
    await search.click();
    await buyer.getByTestId('customer-order-receipt').getByText('هذا الطلب غير متاح لهذا الحساب.',{exact:true}).waitFor();
    await buyer.getByRole('button',{name:'العودة إلى طلباتي',exact:true}).click();
    await history.getByTestId('customer-order-lookup').waitFor();
   }
   await number.fill(String(Number.MAX_SAFE_INTEGER));
   await search.click();
   await buyer.getByTestId('customer-order-receipt').getByText('هذا الطلب غير متاح لهذا الحساب.',{exact:true}).waitFor();
   await buyer.getByRole('button',{name:'العودة إلى طلباتي',exact:true}).click();
   await history.getByTestId('customer-order-lookup').waitFor();

   await filter('قيد التنفيذ',false).click();
   if(process.argv[2]==='order-history-with-conversation'){
    const conversation=history.getByTestId(`customer-history-order-${currentId}`);
    await conversation.getByRole('button',{name:'محادثة الطلب',exact:true}).click();
    await conversation.getByText('رد اختبار التاجر',{exact:true}).waitFor();
    await conversation.getByLabel('نص الرسالة',{exact:true}).fill('مسودة خاصة بالطلب الجاري');
    await filter('الطلبات السابقة',false).click();
    const pastConversation=history.getByTestId(`customer-history-order-${pastId}`);
    await pastConversation.getByRole('button',{name:'محادثة الطلب',exact:true}).click();
    await pastConversation.getByTestId(`order-conversation-${pastId}`).waitFor();
    assert.equal(await pastConversation.getByLabel('نص الرسالة',{exact:true}).count(),0);
    assert.equal(await pastConversation.getByText('مسودة خاصة بالطلب الجاري',{exact:true}).count(),0);
    await filter('قيد التنفيذ',false).click();
    await conversation.getByRole('button',{name:'محادثة الطلب',exact:true}).click();
    assert.equal(await conversation.getByLabel('نص الرسالة',{exact:true}).inputValue(),'مسودة خاصة بالطلب الجاري');
    await conversation.getByLabel('نص الرسالة',{exact:true}).fill('رسالة من التطبيق');
    const messagePath=`/orders/${currentId}/conversation/messages`;
    let attempts=0,originalCommand;
    const loseMessage=async route=>{
     if(route.request().method()!=='POST')return route.continue();
     const command=route.request().postDataJSON();
     if(++attempts===1){
      originalCommand=command;
      assert.equal((await route.fetch()).status(),200);
      return route.abort();
     }
     assert.deepEqual(command,originalCommand);
     return route.continue();
    };
    await buyer.route(u=>u.pathname===messagePath,loseMessage);
    await conversation.getByRole('button',{name:'إرسال الرسالة',exact:true}).click();
    await conversation.getByRole('button',{name:'إعادة محاولة الرسالة نفسها',exact:true}).waitFor();
    await history.getByTestId(`customer-history-order-${currentId}`).getByRole('button',{name:'عرض إيصال الطلب',exact:true}).click();
    const receiptConversation=buyer.getByTestId(`order-conversation-${currentId}`);
    await receiptConversation.getByRole('button',{name:'محادثة الطلب',exact:true}).click();
    await receiptConversation.getByRole('button',{name:'إعادة محاولة الرسالة نفسها',exact:true}).click();
    await receiptConversation.getByText('رسالة من التطبيق',{exact:true}).waitFor();
    await buyer.getByRole('button',{name:'العودة إلى طلباتي',exact:true}).click();
    await buyer.getByTestId('customer-order-history').waitFor();
    assert.equal(attempts,2);
    const merchant=await open('merchant',merchantLogin);
    await openMerchantOrders(merchant);
    const merchantLookup=merchant.getByTestId('merchant-order-lookup');
    await merchantLookup.getByLabel('رقم الطلب',{exact:true}).fill(String(currentId));
    await merchantLookup.getByRole('button',{name:'البحث برقم الطلب',exact:true}).click();
    const merchantCard=merchant.getByText(new RegExp(`طلب #${currentId} —`)).locator('..');
    await merchantCard.getByRole('button',{name:'محادثة الطلب',exact:true}).click();
    await merchantCard.getByText('رسالة من التطبيق',{exact:true}).waitFor();
    await merchantCard.getByLabel('نص الرسالة',{exact:true}).fill('رد من التطبيق');
    await merchantCard.getByRole('button',{name:'إرسال الرسالة',exact:true}).click();
    await merchantCard.getByText('رد من التطبيق',{exact:true}).waitFor();
    await merchantCard.getByRole('button',{name:'تحديد الرسائل كمقروءة',exact:true}).click();
    await merchantCard.getByText('تم تحديد الرسائل المعروضة وما قبلها كمقروءة.',{exact:true}).waitFor();
    await merchant.getByRole('button',{name:'الإشعارات',exact:true}).click();
    await merchant.getByRole('button',{name:'سجل إشعارات الرسائل',exact:true}).click();
    const merchantHistory=merchant.getByTestId('order-notification-history');
    await merchantHistory.getByRole('button',{name:new RegExp(`طلب رقم ${currentId} · مقروءة`)}).click();
    await merchantCard.getByRole('button',{name:'محادثة الطلب',exact:true}).waitFor();
    if(process.env.BTHWANI_CONVERSATION_SHOT){
     await merchantCard.getByTestId(`order-conversation-${currentId}`).screenshot({path:process.env.BTHWANI_CONVERSATION_SHOT});
    }
    await coverage.finish(merchant);
    await merchant.close();
    const inbox=buyer.getByTestId('order-message-notifications');
    await inbox.getByRole('button',{name:new RegExp(`طلب رقم ${currentId} ·`)}).click({timeout:30000});
    await buyer.waitForURL(u=>u.searchParams.get('conversation')===String(currentId));
    await buyer.getByText('رد من التطبيق',{exact:true}).waitFor();
    const readPath=`/orders/${currentId}/conversation/read`;
    let readAttempts=0,readCommand;
    const readRoute=u=>u.pathname===readPath;
    const readHandler=async route=>{
     const command=route.request().postDataJSON();
     if(++readAttempts===1){
      readCommand=command;
      assert.equal((await route.fetch()).status(),200);
      return route.abort();
     }
     assert.deepEqual(command,readCommand);
     return route.continue();
    };
    await buyer.route(readRoute,readHandler);
    await buyer.getByRole('button',{name:'تحديد الرسائل كمقروءة',exact:true}).click();
    await buyer.getByText('لم يتأكد تحديث حالة القراءة. يمكنك إعادة المحاولة.',{exact:true}).waitFor();
    await buyer.getByRole('button',{name:'تحديد الرسائل كمقروءة',exact:true}).click();
    await buyer.getByText('تم تحديد الرسائل المعروضة وما قبلها كمقروءة.',{exact:true}).waitFor();
    assert.equal(readAttempts,2);
    await buyer.unroute(readRoute,readHandler);
    await buyer.getByLabel('نص الرسالة',{exact:true}).fill('مسودة قبل إلغاء الوصول');
    await buyer.route(u=>u.pathname===readPath,route=>route.fulfill({status:404,json:{error:'not found'}}),{times:1});
    await buyer.getByRole('button',{name:'تحديد الرسائل كمقروءة',exact:true}).click();
    await buyer.getByText('لم تعد المحادثة متاحة لهذا الحساب.',{exact:true}).waitFor();
    assert.equal(await buyer.getByLabel('نص الرسالة',{exact:true}).count(),0);
    assert.equal(await buyer.getByText('رد من التطبيق',{exact:true}).count(),0);
    await buyer.getByRole('button',{name:'إعادة القراءة',exact:true}).click();
    await buyer.getByText('رد من التطبيق',{exact:true}).waitFor();
    assert.equal(await buyer.getByLabel('نص الرسالة',{exact:true}).inputValue(),'');
    await buyer.getByLabel('نص الرسالة',{exact:true}).fill('مسودة بعد العودة');
    let resume,started;
    const gate=new Promise(resolve=>{resume=resolve});
    const seen=new Promise(resolve=>{started=resolve});
    const messageRead=u=>u.pathname===messagePath;
    const delayed=async route=>{
     if(route.request().method()!=='GET')return route.fallback();
     const response=await route.fetch();started();await gate;return route.fulfill({response});
    };
    await buyer.route(messageRead,delayed);
    try{
     await buyer.evaluate(()=>{
      Object.defineProperty(document,'visibilityState',{configurable:true,value:'hidden'});
      document.dispatchEvent(new Event('visibilitychange'));
     });
     await buyer.getByText('رد من التطبيق',{exact:true}).waitFor({state:'hidden'});
     await buyer.evaluate(()=>{
      Object.defineProperty(document,'visibilityState',{configurable:true,value:'visible'});
      document.dispatchEvent(new Event('visibilitychange'));
     });
     await seen;
     assert.equal(await buyer.getByText('رد من التطبيق',{exact:true}).count(),0);
     assert.equal(await buyer.getByLabel('نص الرسالة',{exact:true}).count(),0);
    }finally{resume()}
    await buyer.getByText('رد من التطبيق',{exact:true}).waitFor();
    assert.equal(await buyer.getByLabel('نص الرسالة',{exact:true}).inputValue(),'مسودة بعد العودة');
    await buyer.unroute(messageRead,delayed);
    const denyRead=route=>route.fulfill({status:404,json:{error:'not found'}});
    await buyer.route(messageRead,denyRead);
    const deniedResponse=buyer.waitForResponse(r=>new URL(r.url()).pathname===messagePath&&r.status()===404);
    await buyer.evaluate(()=>{
     Object.defineProperty(document,'visibilityState',{configurable:true,value:'hidden'});
     document.dispatchEvent(new Event('visibilitychange'));
     Object.defineProperty(document,'visibilityState',{configurable:true,value:'visible'});
     document.dispatchEvent(new Event('visibilitychange'));
    });
    await deniedResponse;
    await buyer.getByText('لم تعد المحادثة متاحة لهذا الحساب.',{exact:true}).waitFor();
    assert.equal(await buyer.getByLabel('نص الرسالة',{exact:true}).count(),0);
    await buyer.unroute(messageRead,denyRead);
    await buyer.getByRole('button',{name:'إعادة القراءة',exact:true}).click();
    await buyer.getByText('رد من التطبيق',{exact:true}).waitFor();
    assert.equal(await buyer.getByLabel('نص الرسالة',{exact:true}).inputValue(),'');
    await buyer.getByRole('button',{name:'العودة إلى طلباتي',exact:true}).click();
    await history.waitFor();
    await buyer.route(u=>u.pathname==='/me/order-message-history',route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
    await buyer.getByRole('button',{name:'سجل إشعارات الرسائل',exact:true}).click();
    await buyer.getByText('تعذّر تحميل سجل الإشعارات.',{exact:true}).waitFor();
    await buyer.getByRole('button',{name:'تحديث السجل',exact:true}).click();
    await buyer.getByTestId('order-notification-history').getByRole('button',{name:new RegExp(`طلب رقم ${currentId} · مقروءة`)}).first().click();
    await buyer.waitForURL(u=>u.searchParams.get('conversation')===String(currentId));
    await buyer.getByRole('button',{name:'العودة إلى طلباتي',exact:true}).click();
    await history.waitFor();
   }
   await history.getByTestId(`customer-history-order-${currentId}`).getByRole('button',{name:'عرض إيصال الطلب',exact:true}).click();
   await buyer.waitForURL(u=>u.searchParams.get('order')===String(currentId));
   const receipt=buyer.getByTestId('customer-order-receipt');
   const receiptTitle=receipt.getByText(`طلب رقم ${currentId}`,{exact:true});
   await receiptTitle.waitFor();
   assert.equal(await receipt.getByRole('button',{name:'إلغاء الطلب',exact:true}).count(),0);
   assert.equal(await receipt.getByRole('button',{name:'الدفع بالمحفظة',exact:true}).count(),0);
   let listRequests=0;
   const blockList=route=>{listRequests++;return failRead(route);};
   await buyer.route(ordersPage,blockList);
   await coverage.checkpoint(buyer);await buyer.reload();
   await receiptTitle.waitFor();
   assert.equal(listRequests,0,'an existing receipt must not depend on the orders list');

   const receiptURL=u=>u.pathname===`/orders/${currentId}`;
   await buyer.route(receiptURL,failRead);
   await refresh.click();
   await receipt.getByText('تعذّر تحميل الإيصال. حاول التحديث.',{exact:true}).waitFor();
   assert.equal(await receiptTitle.count(),0);
   await buyer.unroute(receiptURL,failRead);
   await refresh.click();
   await receiptTitle.waitFor();
   assert.equal(listRequests,0);
   await buyer.unroute(ordersPage,blockList);

   const meURL=url+'/me';
   const deniedRead=buyer.waitForResponse(r=>r.url()===meURL&&r.status()===503,{timeout:30000});
   await buyer.route(meURL,failRead,{times:1});
   await deniedRead;
   const accountRetry=buyer.getByRole('alert').filter({hasText:'تعذّر تحديث البيانات مؤقتًا. ستُعاد المحاولة تلقائيًا.'});
   await accountRetry.waitFor();
   assert.equal(await receiptTitle.count(),0,'an unverified account must not keep displaying the receipt');
   await receiptTitle.waitFor({timeout:25000});
   await accountRetry.waitFor({state:'detached'});


   await logoutWorkspace(buyer,'customer');
   const login=buyer.getByRole('button',{name:'دخول',exact:true});
   await login.waitFor();
   await buyer.getByLabel('البريد الإلكتروني').fill(captain[0]);
   await buyer.getByLabel('كلمة المرور').fill(captain[1]);
   await login.click();
   await receipt.getByText('هذا الطلب غير متاح لهذا الحساب.',{exact:true}).waitFor();
   assert.equal(await receiptTitle.count(),0);
   await buyer.getByRole('button',{name:'العودة إلى طلباتي',exact:true}).click();
   await buyer.waitForURL(u=>!u.searchParams.has('order'));
   if(otherId===null){
    await buyer.getByText('لا توجد طلبات بعد.',{exact:true}).waitFor();
   }else{
    await filter('كل الطلبات',true).waitFor();
    await row(otherId).waitFor();
   }
   assert.equal(await row(pastId).count(),0);
   assert.equal(await row(currentId).count(),0);
   assert.ok(await buyer.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   await buyer.setViewportSize({width:1280,height:800});
   assert.ok(await buyer.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   await coverage.checkpoint(buyer);await buyer.goto(url+'/?order=0');
   await buyer.getByText('رابط الطلب غير صالح.',{exact:true}).waitFor();
   console.log('PASS Customer filters and read-only receipt survive reload and fail closed across accounts');
   return;
  }
  if(process.argv[2]==='merchant-order-pages'){
   const page=await open('merchant',merchantLogin);
   await page.setViewportSize({width:390,height:844});
   await openMerchantOrders(page);
   const {storeId,newest,older,active}=review;
   const row=id=>page.getByText(new RegExp(`طلب #${id} —`));
   const button=name=>page.getByRole('button',{name,exact:true});
   await row(newest).waitFor();
   assert.equal(await row(older).count(),0);
   const reads=[];
   page.on('request',r=>{
    const path=new URL(r.url()).pathname;
    if(r.method()==='GET'&&path.startsWith(`/stores/${storeId}/`)&&!path.endsWith('/orders/page')&&
     !path.endsWith('/order-message-notifications'))reads.push(path);
   });
   await button('طلبات المتجر السابقة').click();
   await button('عرض طلبات أقدم').click();
   await row(older).waitFor();
   assert.equal(await row(newest).count(),0);
   await button('الصفحة الأحدث').click();
   await row(newest).waitFor();
   await button('طلبات قيد التنفيذ').click();
   await row(active).waitFor();
   assert.equal(await row(newest).count(),0);
   assert.deepEqual(reads,[],'page changes must not re-read stock, availability or the legacy list');
   const route=u=>u.pathname===`/stores/${storeId}/orders/page`;
   const failure=r=>r.fulfill({status:503,json:{error:'unavailable'}});
   await page.route(route,failure);
   await button('تحديث الطلبات والتوصيل').click();
   await page.getByText('تعذّر عرض طلبات المتجر. أعد المحاولة.',{exact:true}).waitFor();
   assert.equal(await row(active).count(),0);
   assert.equal(await page.getByText('لا توجد طلبات قيد التنفيذ.',{exact:true}).count(),0);
   await page.unroute(route,failure);
   await button('تحديث الطلبات والتوصيل').click();
   await row(active).waitFor();
   const availabilityRoute=u=>u.pathname===`/stores/${storeId}/availability`;
   await page.route(availabilityRoute,failure);
   const availabilityFailure=page.waitForResponse(r=>availabilityRoute(new URL(r.url()))&&r.status()===503);
   await button('تحديث الطلبات والتوصيل').click();
   await availabilityFailure;
   await row(active).waitFor();
   await page.unroute(availabilityRoute,failure);
   await button('تحديث الطلبات والتوصيل').click();
   await row(active).waitFor();
   assert.equal(await row(newest).count(),0);
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   const activeCard=row(active).locator('..');
   const summaryResponse=page.waitForResponse(r=>r.request().method()==='GET'&&
    new URL(r.url()).pathname===`/stores/${storeId}/orders/summary`);
   await activeCard.getByRole('button',{name:'قبول الطلب',exact:true}).click();
   await activeCard.getByText(new RegExp(`طلب #${active} — مقبول`)).waitFor();
   const summary=await (await summaryResponse).json();
   assert.equal(summary.storeId,storeId);
   assert.ok(summary.accepted>=1,'accepted order is reflected in the Store summary');
   console.log('PASS Merchant bounded order pages, active queue and unavailable read recovery');
   return;
  }
  if(process.argv[2]==='tracked-bundle-assembly'){
   const page=await open('merchant',merchantLogin);
   const openAssembly=async()=>{
    await openMerchantSection(page,'المنتجات والمخزون',storeName);
    await page.getByRole('button',{name:'معاينة توفر الحزمة',exact:true}).click();
   };
   await openAssembly();
   await page.getByRole('button',{name:'عرض المسودات المحفوظة',exact:true}).click();
   await page.getByRole('button',{name:'تجميع الحزمة حزمة الدفعات',exact:true}).click();
   await page.getByLabel('البحث عن عرض الناتج').fill(String(review.output));
   await page.getByRole('button',{name:new RegExp('ناتج التجميع.*'+review.output)}).click();
   await page.getByLabel('عدد الحزم للتجميع').fill('2');
   await page.getByLabel('رمز دفعة الناتج (اختياري للمكونات المتتبعة)').fill('OUT');
   await page.getByRole('button',{name:'مراجعة التجميع',exact:true}).click();
   const path=`/stores/${review.store}/bundle-assemblies`;
   let original;
   await page.route(u=>u.pathname===path,async route=>{
    original=route.request().postDataJSON();assert.equal(original.outputLotCode,'OUT');
    assert.equal((await route.fetch()).status(),200);await route.abort();
   },{times:1});
   await page.getByRole('button',{name:'تأكيد تسجيل التجميع',exact:true}).click();
   await page.getByText('لم تتأكد النتيجة. أعد تأكيد محاولة التجميع نفسها.').waitFor();
   await coverage.checkpoint(page);await page.reload();await openAssembly();
   let retry;
   await page.route(u=>u.pathname===path,async route=>{retry=route.request().postDataJSON();await route.continue()},{times:1});
   const response=page.waitForResponse(r=>new URL(r.url()).pathname===path&&r.request().method()==='POST');
   await page.getByRole('button',{name:'إعادة تأكيد التجميع',exact:true}).click();
   const receipt=await (await response).json();
   assert.deepEqual(retry,original);assert.equal(receipt.lotTrace.output.code,'OUT');
   await page.getByText(/تم تأكيد التجميع.*الدفعة OUT/).waitFor();
   await page.getByText(/دفعة المكوّن A · 2 · الصلاحية/).waitFor();
   await page.getByText(/دفعة المكوّن B · 2 · الصلاحية/).waitFor();
   console.log('PASS Merchant tracked bundle assembly and lost response recovery');
   return;
  }
  if(process.argv[2]==='expired-held-lot-replacement'){
   const page=await open('merchant',merchantLogin);
   await openMerchantOrders(page);
   const order=review.order;
   const card=page.getByText(new RegExp('طلب #'+order.id+' —')).locator('..');
   const path=`/stores/${order.storeId}/orders/${order.id}/transition`;
   await card.getByRole('button',{name:'مراجعة دفعات الطلب',exact:true}).click();
   await card.getByRole('button',{name:'استبدال الدفعات المنتهية',exact:true}).click();
   await card.getByText('سيُستبدل المحجوز المنتهي بدفعات صالحة مسجلة في الموقع نفسه إن توفرت.',{exact:true}).waitFor();
   let writes=0;
   await page.route(u=>u.pathname===path,async route=>{
    assert.equal(++writes,1);
    assert.deepEqual(route.request().postDataJSON(),{action:'replace_expired_lots',revision:order.revision});
    assert.equal((await route.fetch()).status(),200);
    await route.abort();
   });
   const lost=page.waitForEvent('requestfailed',{predicate:r=>new URL(r.url()).pathname===path&&r.method()==='POST'});
   await card.getByRole('button',{name:'تأكيد استبدال الدفعات',exact:true}).click();
   await lost;
   await card.getByRole('button',{name:'مراجعة دفعات الطلب',exact:true}).click();
   await card.getByText('لم نجد دفعات مسجلة محجوزة تجاوزت صلاحيتها.',{exact:true}).waitFor();
   assert.equal(writes,1);
   console.log('PASS Merchant confirms expired lot replacement and reads back after a lost reply');
   return;
  }
  if(['merchant-order-recovery','merchant-rejection'].includes(process.argv[2])){
   const page=await open('merchant',merchantLogin);
   if(review.accept){
    await openMerchantSection(page,'نظرة عامة',storeName);
    await page.getByTestId('merchant-current-orders').getByRole('button',{name:'عرض الطلبات بانتظار القبول',exact:true}).click();
    await merchantOrderRecovery(page,review.accept);
   }else await openMerchantOrders(page);
   const {reject:rejected,stockBefore:before}=review;
   const path=`/stores/${rejected.storeId}/orders/${rejected.id}/transition`;
   const card=page.getByText(new RegExp(`طلب #${rejected.id} —`)).locator('..');
   const reviewPath=`/stores/${rejected.storeId}/orders/${rejected.id}/stock-review`;
   await page.route(u=>u.pathname===reviewPath,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
   await card.getByRole('button',{name:'مراجعة دفعات الطلب',exact:true}).click();
   await card.getByText('تعذّر التحقق من صلاحية الدفعات المحجوزة.',{exact:true}).waitFor();
   const reviewLots=Array.from({length:100},(_,i)=>({lotId:`00000000-0000-4000-8000-${String(i+1).padStart(12,'0')}`,
    code:'LOT-'+(i+1),unit:'piece',expiresOn:'2020-01-01',quantity:2}));
   await page.route(u=>u.pathname===reviewPath,route=>route.fulfill({json:{orderId:rejected.id,
    next:reviewLots[99].lotId,lots:reviewLots}}),{times:1});
   await card.getByRole('button',{name:'إعادة مراجعة الدفعات',exact:true}).click();
   await card.getByText('يتضمن الطلب دفعات محجوزة انتهت صلاحيتها. راجعها قبل التسليم. لم تتغير حالة الطلب.',{exact:true}).waitFor();
   await card.getByText('LOT-1 · 2 piece · انتهاء الصلاحية 2020-01-01',{exact:true}).waitFor();
   await page.route(u=>u.pathname===reviewPath,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
   await card.getByRole('button',{name:'عرض دفعات أخرى',exact:true}).click();
   await card.getByText('تعذّر التحقق من صلاحية الدفعات المحجوزة.',{exact:true}).waitFor();
   await page.route(u=>u.pathname===reviewPath,route=>{
    assert.equal(new URL(route.request().url()).searchParams.get('after'),reviewLots[99].lotId);
    return route.fulfill({json:{orderId:rejected.id,next:null,lots:[{...reviewLots[0],
     lotId:'00000000-0000-4000-8000-000000000101',code:'LOT-101'}]}});
   },{times:1});
   await card.getByRole('button',{name:'إعادة مراجعة الدفعات',exact:true}).click();
   await card.getByText('LOT-101 · 2 piece · انتهاء الصلاحية 2020-01-01',{exact:true}).waitFor();
   await card.getByRole('button',{name:'مراجعة دفعات الطلب',exact:true}).click();
   await card.getByText('لم نجد دفعات مسجلة محجوزة تجاوزت صلاحيتها.',{exact:true}).waitFor();
   const reject=card.getByRole('button',{name:'رفض الطلب',exact:true});
   const confirm=card.getByRole('button',{name:'تأكيد رفض الطلب',exact:true});
   let writes=0;
   const countWrite=r=>{if(r.method()==='POST'&&new URL(r.url()).pathname===path)writes++};
   const inventoryTab=page.getByRole('button',{name:'المنتجات والمخزون',exact:true});
   const ordersTab=page.getByRole('button',{name:'الطلبات',exact:true});
   await inventoryTab.click();
   const catalogPath=`/stores/${rejected.storeId}/items`;
   const offer=page.getByTestId('catalog-offer-'+rejected.items[0].itemId);
   const stockQuantity=quantity=>offer.getByText(new RegExp(` · المخزون ${quantity} · متاح$`));
   const oldStock=stockQuantity(before);
   const newStock=stockQuantity(before+rejected.items[0].quantity);
   await oldStock.waitFor();
   await ordersTab.click();
   page.on('request',countWrite);
   await reject.click();
   await confirm.waitFor({timeout:5000});
   assert.equal(writes,0);
   await card.getByRole('button',{name:'رجوع',exact:true}).click();
   assert.equal(await confirm.count(),0);
   await reject.click();
   await confirm.waitFor();
   const fetched=page.waitForResponse(r=>new URL(r.url()).pathname===`/stores/${rejected.storeId}/orders/page`&&r.status()===200);
   await page.getByRole('button',{name:'تحديث الطلبات والتوصيل',exact:true}).click();
   await fetched;
   await reject.waitFor();
   assert.equal(await confirm.count(),0);
   assert.equal(writes,0);
   await reject.click();
   let committed;
   await page.route(u=>u.pathname===path,async route=>{
    assert.deepEqual(route.request().postDataJSON(),{action:'reject',revision:rejected.revision});
    const response=await route.fetch();
    assert.equal(response.status(),200);
    committed=await response.json();
    await page.route(u=>u.pathname===catalogPath,read=>
     read.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
    await route.abort();
   },{times:1});
   await confirm.click();
   await page.getByText('تم التحقق من حالة الطلب بعد إعادة القراءة.',{exact:true}).waitFor();
   if(review.accept){
    await card.waitFor({state:'detached'});
   }else{
    await page.getByText(new RegExp(`طلب #${rejected.id} — مرفوض`)).waitFor();
    assert.equal(await reject.count(),0,'a confirmed rejection cannot be replayed from the all-orders view');
   }
   assert.equal(committed?.status,'rejected');
   await inventoryTab.click();
   const refreshCatalog=page.getByRole('button',{name:'تحديث المنتجات والمخزون',exact:true});
   await refreshCatalog.waitFor({timeout:5000});
   assert.equal(await oldStock.count(),0,'unknown inventory must not leave an editable stale quantity');
   await refreshCatalog.click({timeout:8000});
   await newStock.waitFor({timeout:5000});
   assert.equal(writes,1);
   page.off('request',countWrite);
   console.log('PASS one confirmed rejection restores authoritative order and inventory after lost reply and failed stock read');
   return;
  }
  if(process.argv[2]==='pickup-branch'){
   const merchant=await open('merchant',merchantLogin);
   await openMerchantSettings(merchant,'الفروع',storeName);
   const panel=merchant.getByTestId('store-branches');
   await panel.getByRole('button',{name:'عرض الفروع',exact:true}).click();
   await panel.getByRole('button',{name:'تعديل فرع فرع الاستلام التجريبي',exact:true}).click();
   await panel.getByRole('button',{name:'إتاحة العنوان للعملاء للاستلام',exact:true}).click();
   const path=`/stores/${review.storeId}/branches/${review.branchId}`;
   const published=merchant.waitForResponse(r=>new URL(r.url()).pathname===path&&r.request().method()==='PUT');
   await panel.getByRole('button',{name:'حفظ الفرع',exact:true}).click();
   const branchResponse=await published;
   assert.equal(branchResponse.status(),200);
   const branch=await branchResponse.json();
   assert.equal(branch.pickupPublic,true);
   assert.equal(branch.revision,'2');
   const buyer=await open('customer',customer,'account');
   // Explicitly published branch pickup works on the direct Store route,
   // including Stores that have not consented to marketplace discovery.
   await coverage.checkpoint(buyer);
   await buyer.goto(url+'/store/'+review.storeId);
   await buyer.getByTestId('market-offer-'+review.items[0].itemId).getByRole('button',{name:/^إضافة /}).click();
   const locations=buyer.getByTestId('checkout-pickup-branches');
   const branchChoice=locations.getByRole('button',{name:/فرع الاستلام التجريبي.*شارع الاختبار 17/});
   assert.ok(await buyer.getByRole('button',{name:'تأكيد الطلب',exact:true}).isDisabled());
   await buyer.getByText(/الرصيد المركزي لا يكفي لجميع الأصناف/).waitFor();
   await branchChoice.click();
   const toggle=async expected=>{
    await panel.getByRole('button',{name:'تعديل فرع فرع الاستلام التجريبي',exact:true}).click();
    await panel.getByRole('button',{name:'إتاحة العنوان للعملاء للاستلام',exact:true}).click();
    const saved=merchant.waitForResponse(r=>new URL(r.url()).pathname===path&&r.request().method()==='PUT');
    await panel.getByRole('button',{name:'حفظ الفرع',exact:true}).click();
    const result=await saved;
    assert.equal(result.status(),200);
    const row=await result.json();
    assert.equal(row.pickupPublic,expected);
    return row.revision;
   };
   const confirm=buyer.getByRole('button',{name:'تأكيد الطلب',exact:true});
   await toggle(false);
   await buyer.getByRole('button',{name:'تحديث المتجر والعروض',exact:true}).click();
   await locations.getByText('تغيّر فرع الاستلام المختار. اختر موقعًا متاحًا قبل التأكيد.',{exact:true}).waitFor();
   assert.ok(await confirm.isDisabled());
   const currentRevision=await toggle(true);
   await buyer.getByRole('button',{name:'تحديث المتجر والعروض',exact:true}).click();
   await branchChoice.waitFor();
   assert.ok(await confirm.isDisabled());
   await branchChoice.click();
   const committed=buyer.waitForResponse(r=>r.url()===url+'/orders'&&r.request().method()==='POST');
   await confirm.click();
   const received=await committed;
   assert.equal(received.status(),200);
   assert.deepEqual(received.request().postDataJSON().pickupSelection,{branchId:review.branchId,revision:currentRevision});
   const order=await received.json();
   await buyer.getByRole('button',{name:`عرض إيصال الطلب رقم ${order.id}`,exact:true}).click();
   await buyer.getByTestId('customer-order-receipt').getByText(/الاستلام من:.*شارع الاختبار 17/).waitFor();
   await openMerchantOrders(merchant);
   await merchant.getByRole('button',{name:'تحديث الطلبات والتوصيل',exact:true}).click();
   await merchant.getByText(new RegExp('طلب #'+order.id+' —')).locator('..').getByText(/الاستلام من:.*شارع الاختبار 17/).waitFor();
   console.log('PASS Merchant explicitly publishes a pickup branch and Customer selects it into the immutable receipt');
   return;
  }
  if(process.argv[2]==='branches'){
   const page=await open('merchant',merchantLogin);
   await openMerchantSettings(page,'استقبال الطلبات',storeName);
   await page.getByLabel('سبب الإيقاف المؤقت (اختياري)',{exact:true}).fill('إيقاف تجريبي للمراجعة');
   await page.getByRole('button',{name:'إيقاف استقبال الطلبات مؤقتًا',exact:true}).click();
   await page.getByText('تم إيقاف استقبال الطلبات مؤقتًا.',{exact:true}).waitFor();
   await openMerchantSection(page,'نظرة عامة',storeName);
   const intake=page.getByTestId('merchant-intake-status');
   await intake.getByText('استقبال الطلبات متوقف.',{exact:true}).waitFor();
   await intake.getByText('إيقاف تجريبي للمراجعة',{exact:true}).waitFor();
   if(process.env.BTHWANI_INTAKE_SCREENSHOT){
    await intake.screenshot({path:process.env.BTHWANI_INTAKE_SCREENSHOT});
    await page.setViewportSize({width:1280,height:800});
    await intake.screenshot({path:process.env.BTHWANI_INTAKE_SCREENSHOT.replace(/\.png$/,'-wide.png')});
    await page.setViewportSize({width:390,height:844});
   }
   await intake.getByRole('button',{name:'إعداد استقبال الطلبات',exact:true}).click();
   await page.getByRole('button',{name:'فتح استقبال الطلبات',exact:true}).click();
   await page.getByText('تم فتح استقبال الطلبات.',{exact:true}).waitFor();
   await openMerchantSection(page,'نظرة عامة',storeName);
   await intake.getByText('تسمح إعدادات الاستقبال الحالية بطلبات جديدة.',{exact:true}).waitFor();
   await intake.getByRole('button',{name:'تحديث حالة الاستقبال',exact:true}).click();
   await intake.getByText('تسمح إعدادات الاستقبال الحالية بطلبات جديدة.',{exact:true}).waitFor();
   await openMerchantSettings(page,'الفروع',storeName);
   const panel=page.getByTestId('store-branches');
   await panel.getByRole('button',{name:'عرض الفروع',exact:true}).click();
   await panel.getByText('لا توجد فروع مسجلة.',{exact:true}).waitFor();
   await panel.getByRole('button',{name:'إضافة فرع',exact:true}).click();
   await panel.getByLabel('اسم الفرع',{exact:true}).fill('فرع الاختبار');
   await panel.getByLabel('عنوان الفرع',{exact:true}).fill('شارع 11 مبنى 2');
   await panel.getByRole('button',{name:areaLabel,exact:true}).click();
   await panel.getByRole('button',{name:'تفعيل الفرع في السجل',exact:true}).click();
   const path=`/stores/${review.storeId}/branches/`;
   let original;
   await page.route(u=>u.pathname.startsWith(path),async route=>{
    original={url:route.request().url(),body:route.request().postDataJSON()};
    assert.equal((await route.fetch()).status(),200);
    await route.abort();
   },{times:1});
   await panel.getByRole('button',{name:'حفظ الفرع',exact:true}).click();
   const retry=panel.getByRole('button',{name:'إعادة إرسال التعديل نفسه',exact:true});
   await retry.waitFor();
   assert.ok(await panel.getByLabel('اسم الفرع',{exact:true}).isDisabled());
   const read=page.waitForResponse(r=>new URL(r.url()).pathname.startsWith(path)&&r.request().method()==='PUT');
   await retry.click();
   const result=await read;
   assert.equal(result.status(),200);
   assert.deepEqual({url:result.url(),body:result.request().postDataJSON()},original);
   const saved=await result.json();
   assert.equal(saved.revision,'1');
   await panel.getByRole('button',{name:'تعديل فرع فرع الاختبار',exact:true}).waitFor();
   await page.reload();
   await openMerchantSettings(page,'الفروع',storeName);
   await panel.getByRole('button',{name:'عرض الفروع',exact:true}).click();
   await panel.getByText('الفرع مفعّل في السجل',{exact:true}).waitFor();
   assert.equal(await panel.getByRole('button',{name:'تعديل فرع فرع الاختبار',exact:true}).count(),1);
   console.log('PASS Merchant registers a real scoped branch, retries the lost response and reads the same branch after reload');
   return;
  }
  if(process.argv[2]==='sources'){
   const merchantContext=await browser.newContext();
   const merchant=await merchantContext.newPage({viewport:{width:390,height:844}});
   const merchantRoot=path.resolve(process.env.BTHWANI_WORKTREE,'apps/merchant/dist');
   await merchant.route(url+'/**',route=>{
    const pathname=new URL(route.request().url()).pathname;
    if(pathname==='/')return route.fulfill({path:path.join(merchantRoot,'index.html')});
    if(pathname.startsWith('/_expo/')||pathname.startsWith('/assets/')){
     const file=path.resolve(merchantRoot,'.'+pathname);
     assert.ok(file.startsWith(merchantRoot+path.sep));
     return route.fulfill({path:file});
    }
    return route.continue();
   });
   await coverage.start(merchant,'merchant',url);
   await merchant.goto(url);
   await verifyBrandFont(merchant,'merchant');
   await merchant.getByLabel('البريد الإلكتروني').fill(merchantLogin[0]);
   await merchant.getByLabel('كلمة المرور').fill(merchantLogin[1]);
   await merchant.getByText('دخول',{exact:true}).click();
   const areaURL=url+'/public/service-areas';
   await merchant.route(areaURL,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
   await openMerchantSettings(merchant,'التوصيل والمناطق',storeName);
   const sourcesGroup=merchant.getByTestId('delivery-source-settings');
   const serviceAreas=merchant.getByTestId('service-areas-settings');
   await sourcesGroup.waitFor();
   const missing=serviceAreas.getByText('تعذّر تحميل قائمة مناطق الخدمة.',{exact:true});
   const empty=serviceAreas.getByText('لا توجد مناطق خدمة مفعّلة من التشغيل حاليًا.',{exact:true});
   await missing.or(empty).waitFor();
   assert.equal(await empty.count(),0,'an unavailable area directory is not empty');
   assert.equal(await serviceAreas.getByRole('button',{name:/إزالة المنطقة رقم/}).count(),0);
   assert.ok(await serviceAreas.getByRole('button',{name:'حفظ مناطق التوصيل',exact:true}).isDisabled());
   const disableRes=merchant.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+review.storeId+'/availability'&&r.request().method()==='PUT');
   await sourcesGroup.getByText('كابتن المتجر',{exact:true}).click();
   await merchant.getByText('حفظ طرق الخدمة',{exact:true}).click();
   const disabledResponse=await disableRes;
   const disabledJson=await disabledResponse.json();
   assert.ok(!Object.hasOwn(disabledResponse.request().postDataJSON(),'serviceAreaIds'));
   assert.equal(disabledJson.storeDeliveryEnabled,false);
   assert.equal(disabledJson.platformDeliveryEnabled,true);
   assert.ok(disabledJson.serviceAreas.length>0);
   const heldArea=disabledJson.serviceAreas[0];
   await serviceAreas.getByText(`محفوظة: ${heldArea.cityName} — ${heldArea.serviceAreaName}`,{exact:true}).waitFor();
   const recovered=merchant.waitForResponse(r=>r.url()===areaURL&&r.status()===200);
   await serviceAreas.getByRole('button',{name:'إعادة تحميل مناطق الخدمة',exact:true}).click();
   await recovered;
   await serviceAreas.getByRole('button',{name:`${heldArea.cityName} — ${heldArea.serviceAreaName}`,exact:true,pressed:true}).waitFor();
   await missing.waitFor({state:'detached'});
   assert.ok(await serviceAreas.getByRole('button',{name:'حفظ مناطق التوصيل',exact:true}).isDisabled());

   const buyer=await open('customer',customer);
   await buyer.getByTestId('market-store-'+review.storeId).getByRole('button',{name:'فتح '+storeName,exact:true}).first().click();
   await buyer.getByRole('button',{name:'معلومات المتجر والتوصيل',exact:true}).click();
   const mapButton=buyer.getByRole('button',{name:'فتح الخريطة',exact:true});
   await mapButton.waitFor();
   let mapRequests=0,resolveMap;
   const mapOpened=new Promise(resolve=>{resolveMap=resolve});
   await buyer.context().route('https://www.google.com/maps/**',async route=>{
    mapRequests++;
    const url=new URL(route.request().url());
    assert.equal(url.searchParams.get('query'),'15.3,44.2');
    await route.fulfill({status:200,contentType:'text/plain',body:'Local map handoff test'});
    resolveMap();
   });
   await mapButton.click();
   await buyer.getByText('ستُرسل إحداثيات المتجر المنشورة إلى خرائط Google.',{exact:true}).waitFor();
   await buyer.getByRole('button',{name:'إلغاء',exact:true}).click();
   assert.equal(mapRequests,0,'cancel must not share the public location');
   await mapButton.click();
   await buyer.getByRole('button',{name:'المتابعة إلى خرائط Google',exact:true}).click();
   await Promise.race([mapOpened,new Promise((_,reject)=>setTimeout(()=>reject(new Error('Map handoff did not open')),8000))]);
   assert.equal(mapRequests,1);
   console.log('PASS Store map handoff confirms the published point and cancellation shares nothing');
   const storeHandover=buyer.getByTestId('store-handover-choice');
   await storeHandover.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
   await storeHandover.getByRole('button',{name:'الاستلام من المتجر',exact:true,pressed:true}).waitFor();
   const offerCard=buyer.getByTestId('market-offer-'+review.items[0].itemId);
   await offerCard.getByRole('button',{name:/^تفاصيل /}).click();
   const details=buyer.getByTestId('store-offer-details');
   await details.waitFor();
   await buyer.getByRole('dialog',{name:'تفاصيل المنتج',exact:true}).waitFor();
   await buyer.waitForFunction(()=>{
    let element=document.querySelector('[data-testid="store-offer-details"]');
    if(!element)return false;
    while(element){
     if(Number(getComputedStyle(element).opacity)<0.999)return false;
     element=element.parentElement;
    }
    return true;
   });
   if(process.env.BTHWANI_STORE_DETAILS_SCREENSHOT)await buyer.screenshot({path:process.env.BTHWANI_STORE_DETAILS_SCREENSHOT});
   await buyer.setViewportSize({width:1100,height:850});
   await details.getByRole('button',{name:'إغلاق التفاصيل',exact:true}).waitFor();
   if(process.env.BTHWANI_STORE_DETAILS_SCREENSHOT)await buyer.screenshot({path:process.env.BTHWANI_STORE_DETAILS_SCREENSHOT.replace(/\.png$/,'-wide.png')});
   await buyer.setViewportSize({width:390,height:844});
   await details.getByRole('button',{name:'إضافة للسلة',exact:true}).click();
   await details.getByText('الكمية',{exact:true}).waitFor();
   await buyer.keyboard.press('Escape');
   await details.waitFor({state:'hidden'});
   await offerCard.getByLabel(/كمية /).waitFor();
   assert.equal(await offerCard.getByLabel(/كمية /).inputValue(),'1');
   console.log('PASS Customer adds an offer in the narrow details sheet and retains the cart after dismissal');
   await buyer.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
   const handoverGroup=buyer.getByTestId('checkout-handover-choice');
   await handoverGroup.waitFor();
   await handoverGroup.getByRole('button',{name:'الاستلام من المتجر',exact:true,pressed:true}).waitFor();
   await handoverGroup.getByRole('button',{name:'كابتن بثواني',exact:true}).click();
   await storeHandover.getByRole('button',{name:'التوصيل',exact:true,pressed:true}).waitFor();
   await handoverGroup.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
   await storeHandover.getByRole('button',{name:'الاستلام من المتجر',exact:true,pressed:true}).waitFor();
   await buyer.getByRole('button',{name:'إغلاق الفاتورة',exact:true}).click();
   await storeHandover.getByRole('button',{name:'التوصيل',exact:true}).click();
   await buyer.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
   assert.equal(await handoverGroup.getByText('كابتن بثواني',{exact:true}).count(),1);
   assert.equal(await handoverGroup.getByText('كابتن المتجر',{exact:true}).count(),0);

   const enableRes=merchant.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+review.storeId+'/availability'&&r.request().method()==='PUT');
   await sourcesGroup.getByText('كابتن المتجر',{exact:true}).click();
   await merchant.getByText('حفظ طرق الخدمة',{exact:true}).click();
   const enabledJson=await (await enableRes).json();
   assert.equal(enabledJson.storeDeliveryEnabled,true);
   assert.equal(enabledJson.platformDeliveryEnabled,true);

   await coverage.checkpoint(buyer);await buyer.reload();
   await buyer.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
   await handoverGroup.waitFor();
   assert.equal(await handoverGroup.getByText('كابتن بثواني',{exact:true}).count(),1);
   assert.equal(await handoverGroup.getByText('كابتن المتجر',{exact:true}).count(),1);
   await handoverGroup.getByRole('button',{name:'كابتن المتجر',exact:true}).click();
   const street=handoverGroup.getByLabel('عنوان التوصيل',{exact:true});
   await street.fill('شارع الاختبار مبنى 12');
   await handoverGroup.getByLabel('اسم المستلم',{exact:true}).fill('مستلم اختبار');
   const confirm=buyer.getByRole('button',{name:'تأكيد الطلب',exact:true});
   assert.ok(await confirm.isEnabled());
   const toggleStoreSource=async enabled=>{
    const saved=merchant.waitForResponse(r=>new URL(r.url()).pathname===`/stores/${review.storeId}/availability`&&r.request().method()==='PUT');
    await sourcesGroup.getByText('كابتن المتجر',{exact:true}).click();
    await merchant.getByText('حفظ طرق الخدمة',{exact:true}).click();
    const response=await saved;
    assert.equal(response.status(),200);
    assert.equal((await response.json()).storeDeliveryEnabled,enabled);
   };
   await toggleStoreSource(false);
   await buyer.getByRole('button',{name:'إغلاق الفاتورة',exact:true}).click();
   await buyer.getByRole('button',{name:'تحديث المتجر والعروض',exact:true}).click();
   await buyer.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
   await handoverGroup.getByRole('button',{name:'كابتن المتجر',exact:true}).waitFor({state:'hidden'});
   await handoverGroup.getByText('جهة التوصيل المختارة لم تعد متاحة. اختر طريقة تسليم متاحة.',{exact:true}).waitFor({timeout:5000});
   assert.ok(await confirm.isDisabled());
   assert.equal(await street.inputValue(),'شارع الاختبار مبنى 12');
   await handoverGroup.getByRole('button',{name:'كابتن بثواني',exact:true}).click();
   assert.ok(await confirm.isEnabled());
   await toggleStoreSource(true);
   console.log('PASS Customer must explicitly select another delivery source when the original choice is disabled');
   for(const page of [buyer,merchant])assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   console.log('PASS Store sources and Customer filtering; the saved areas survive a directory outage');
   return;
  }
  if(process.argv[2]==='addresses'){
   const buyer=await open('customer',customer,'account');
   const panel=buyer.getByTestId('customer-addresses-panel');
   await panel.waitFor();
   await panel.getByRole('button',{name:'عنوان توصيل جديد',exact:true}).click();
   const form=panel.getByTestId('address-form');
   await form.waitFor();
   await form.getByLabel('تسمية العنوان').fill('المنزل');
   await form.getByRole('button',{name:areaLabel,exact:true}).click();
   await form.getByLabel('اسم المستلم المحفوظ').fill('علي صالح');
   await form.getByLabel('عنوان التوصيل المحفوظ').fill('شارع مدرم مبنى 1');
   await form.getByLabel('خط عرض العنوان').fill('١٥٫١٢٣٤٥٦٧');
   await form.getByLabel('خط طول العنوان').fill('٤٤٫١٢٣٤٥٦٧');
   const create1=buyer.waitForResponse(r=>new URL(r.url()).pathname==='/me/addresses'&&r.request().method()==='POST');
   await form.getByRole('button',{name:'حفظ العنوان',exact:true}).click();
   const created1=await create1;
   assert.equal(created1.status(),201);
   const homeAddress=await created1.json();
   assert.equal(homeAddress.latitude,15.1234567);
   assert.equal(homeAddress.longitude,44.1234567);
   const homeCard=panel.getByTestId('saved-address-'+homeAddress.id);
   await panel.getByText('عناويني المحفوظة (1)',{exact:true}).waitFor();
   await homeCard.getByRole('button',{name:'تفضيلات جرس الوصول',exact:true}).click();
   await homeCard.getByRole('button',{name:'حفظ تفضيلات الجرس',exact:true}).waitFor();
   await homeCard.getByRole('button',{name:'اهتزاز',exact:true}).click();
   await homeCard.getByRole('button',{name:'تفعيل ساعات الهدوء',exact:true}).click();
   await homeCard.getByLabel('بداية الهدوء').fill('٢٢:٠٠');
   await homeCard.getByLabel('نهاية الهدوء').fill('٠٧:٠٠');
   const bellWrite=buyer.waitForResponse(r=>new URL(r.url()).pathname==='/me/addresses/'+homeAddress.id+'/arrival-bell'&&r.request().method()==='PUT');
   await homeCard.getByRole('button',{name:'حفظ تفضيلات الجرس',exact:true}).click();
   const bellResponse=await bellWrite;
   assert.equal(bellResponse.status(),200);
   assert.deepEqual(await bellResponse.json(),{mode:'vibrate',quietStartMinute:1320,quietEndMinute:420,revision:'1'});
   await homeCard.getByRole('button',{name:'تفضيلات جرس الوصول',exact:true}).click();
   await homeCard.getByRole('button',{name:'تفضيلات جرس الوصول',exact:true}).click();
   await homeCard.getByLabel('بداية الهدوء').waitFor();
   assert.equal(await homeCard.getByLabel('بداية الهدوء').inputValue(),'22:00');
   await homeCard.getByRole('button',{name:'تفضيلات جرس الوصول',exact:true}).click();

   await panel.getByRole('button',{name:'عنوان توصيل جديد',exact:true}).click();
   await form.waitFor();
   assert.ok((await form.boundingBox()).y < (await homeCard.boundingBox()).y);
   await form.getByLabel('تسمية العنوان').fill('العمل');
   await form.getByRole('button',{name:areaLabel,exact:true}).click();
   await form.getByLabel('اسم المستلم المحفوظ').fill('سارة علي');
   await form.getByLabel('عنوان التوصيل المحفوظ').fill('خورمكسر مبنى 9');
   await form.getByLabel('خط عرض العنوان').fill('١٥٫٣');
   await form.getByLabel('خط طول العنوان').fill('٤٤٫٢');
   await form.getByRole('button',{name:'تعيين كعنوان افتراضي',exact:true}).click();
   const create2=buyer.waitForResponse(r=>new URL(r.url()).pathname==='/me/addresses'&&r.request().method()==='POST');
   await form.getByRole('button',{name:'حفظ العنوان',exact:true}).click();
   const created2=await create2;
   assert.equal(created2.status(),201);
   const addr2=await created2.json();
   await panel.getByText('عناويني المحفوظة (2)',{exact:true}).waitFor();

   // Reuse a saved address for browsing without changing account data.
   const locationButton=()=>buyer.getByRole('button',{name:/^اختيار موقع التصفح/});
   const locationDialog=buyer.getByRole('dialog');
   const locationWrites=[];
   const watchLocation=request=>{if(request.method()!=='GET'&&new URL(request.url()).pathname.startsWith('/me/addresses'))locationWrites.push(request.method())};
   buyer.on('request',watchLocation);
   const locationAddressEndpoint=url+'/me/addresses';
   const failLocationAddresses=route=>route.fulfill({status:503,json:{error:'unavailable'}});
   await buyer.route(locationAddressEndpoint,failLocationAddresses);
   await locationButton().click();
   await locationDialog.getByText('تعذر تحميل العناوين المحفوظة.',{exact:true}).waitFor();
   assert.equal(await locationDialog.getByRole('button',{name:/^المنزل ·/}).count(),0);
   await buyer.unroute(locationAddressEndpoint,failLocationAddresses);
   await locationDialog.getByRole('button',{name:'إعادة تحميل المواقع',exact:true}).click();
   await locationDialog.getByRole('button',{name:/^المنزل ·/}).waitFor();
   await locationDialog.getByRole('button',{name:/^المنزل ·/}).click();
   await locationDialog.waitFor({state:'hidden'});
   assert.equal(new URL(buyer.url()).searchParams.get('account'),'1');
   await buyer.getByText('إدارة الحساب',{exact:true}).waitFor();
   await buyer.getByRole('button',{name:/^اختيار موقع التصفح · المنزل/}).waitFor();
   await buyer.getByRole('button',{name:'الدعم',exact:true}).click();
   await buyer.getByRole('button',{name:'العودة إلى المتاجر',exact:true}).click();
   await buyer.getByRole('button',{name:/^اختيار موقع التصفح · المنزل/}).waitFor();
   await buyer.getByRole('button',{name:'المتاجر',exact:true}).first().click();
   await buyer.getByRole('button',{name:'تصفية',exact:true}).click();
   const chosenArea=buyer.getByRole('button',{name:areaLabel,exact:true});
   await chosenArea.waitFor();
   await expect(chosenArea).toHaveAttribute('aria-pressed','true',{timeout:5000});
   // A city selection drops the private label, and choosing the address restores it.
   const chosenCity=buyer.getByRole('button',{name:areaLabel.split(' — ')[0],exact:true});
   await chosenCity.click();
   await expect(chosenCity).toHaveAttribute('aria-pressed','true');
   await buyer.getByRole('button',{name:/^اختيار موقع التصفح · .* · كل مناطق التوصيل/}).waitFor();
   await locationButton().click();
   await locationDialog.getByRole('button',{name:/^المنزل ·/}).click();
   await locationDialog.waitFor({state:'hidden'});
   await buyer.getByRole('button',{name:/^اختيار موقع التصفح · المنزل/}).waitFor();
   await buyer.getByRole('button',{name:'تصفية',exact:true}).click();
   const pickupFilter=buyer.getByRole('button',{name:'يدعم الاستلام',exact:true});
   await pickupFilter.click();
   await buyer.getByRole('button',{name:/^اختيار موقع التصفح · المنزل/}).waitFor();
   await pickupFilter.click();
   await locationButton().click();
   await locationDialog.getByRole('button',{name:'إلغاء تحديد الموقع',exact:true}).click();
   await locationDialog.waitFor({state:'hidden'});
   await buyer.getByRole('button',{name:/^اختيار موقع التصفح · اختر الموقع/}).waitFor();
   assert.deepEqual(locationWrites,[]);
   buyer.off('request',watchLocation);
   await buyer.getByRole('button',{name:'حسابي',exact:true}).first().click();
   await panel.getByText('عناويني المحفوظة (2)',{exact:true}).waitFor();

   // Separate Customer context must see zero addresses from buyer.
   const otherContext=await browser.newContext();
   const otherPage=await otherContext.newPage({viewport:{width:390,height:844}});
   const custRoot=path.resolve(process.env.BTHWANI_WORKTREE,'apps/customer/dist');
   await otherPage.route(url+'/**',route=>{
    const pathname=new URL(route.request().url()).pathname;
    if(pathname==='/'||/^\/store\/[0-9]+$/.test(pathname))return route.fulfill({path:path.join(custRoot,'index.html')});
    if(pathname.startsWith('/_expo/')||pathname.startsWith('/assets/')){
     const file=path.resolve(custRoot,'.'+pathname);
     assert.ok(file.startsWith(custRoot+path.sep));
     return route.fulfill({path:file});
    }
    return route.continue();
   });
   await coverage.start(otherPage,'customer',url);
   await otherPage.goto(url+'/?account=1');
   await verifyBrandFont(otherPage,'customer');
   await otherPage.getByLabel('البريد الإلكتروني').fill(captain[0]);
   await otherPage.getByLabel('كلمة المرور').fill(captain[1]);
   await otherPage.getByText('دخول',{exact:true}).click();
   await otherPage.getByTestId('customer-addresses-panel').getByText('عناويني المحفوظة (0)',{exact:true}).waitFor();
   await otherPage.getByRole('button',{name:/^اختيار موقع التصفح/}).click();
   const otherDialog=otherPage.getByRole('dialog');
   await otherDialog.getByText('مناطق التوصيل',{exact:true}).waitFor();
   assert.equal(await otherDialog.getByRole('button',{name:/^المنزل ·/}).count(),0);
   await otherDialog.getByRole('button',{name:'إغلاق اختيار الموقع'}).click();
   await coverage.finish(otherPage);
   await otherContext.close();

   const addressEndpoint = `${url}/me/addresses`;
   const unavailable = route => route.fulfill({status:503, json:{error:'unavailable'}});
   await buyer.route(addressEndpoint, unavailable);
   const failedRead = buyer.waitForResponse(r=>r.url()===addressEndpoint && r.request().method()==='GET' && r.status()===503);
   await buyer.getByRole('button',{name:'تحديث الآن',exact:true}).click();
   await failedRead;
   await panel.getByText('تعذّر تحميل عناوينك المحفوظة. استخدم تحديث الآن.',{exact:true}).waitFor({timeout:8000});
   assert.equal(await panel.getByText('عناويني المحفوظة (0)',{exact:true}).count(),0);
   assert.ok(await panel.getByRole('button',{name:'عنوان توصيل جديد',exact:true}).isDisabled());
   await buyer.unroute(addressEndpoint, unavailable);
   await buyer.getByRole('button',{name:'تحديث الآن',exact:true}).click();
   await panel.getByText('عناويني المحفوظة (2)',{exact:true}).waitFor();

   const areasEndpoint = `${url}/public/service-areas`;
   await buyer.route(areasEndpoint, unavailable);
   const failedAreas = buyer.waitForResponse(r=>r.url()===areasEndpoint && r.request().method()==='GET' && r.status()===503);
   await buyer.getByRole('button',{name:'تحديث الآن',exact:true}).click();
   await failedAreas;
   await panel.getByText('تعذّر تحميل مناطق الخدمة. استخدم تحديث الآن.',{exact:true}).waitFor({timeout:8000});
   await panel.getByText('عناويني المحفوظة (2)',{exact:true}).waitFor();
   assert.ok(await panel.getByRole('button',{name:'عنوان توصيل جديد',exact:true}).isDisabled());
   await buyer.unroute(areasEndpoint, unavailable);
   await buyer.getByRole('button',{name:'تحديث الآن',exact:true}).click();
   await panel.getByText('عناويني المحفوظة (2)',{exact:true}).waitFor();
   assert.ok(await panel.getByRole('button',{name:'عنوان توصيل جديد',exact:true}).isEnabled());

   const savedCard=panel.getByTestId('saved-address-'+addr2.id);
   await savedCard.getByRole('button',{name:'تعديل',exact:true}).click();
   await savedCard.getByTestId('address-form').waitFor();
   await buyer.keyboard.press('Tab');
   assert.ok(await form.getByLabel('تسمية العنوان').evaluate(node=>node===document.activeElement));
   assert.ok(await homeCard.getByRole('button',{name:'تعديل',exact:true}).isDisabled());
   const savedStreet=form.getByLabel('عنوان التوصيل المحفوظ');
   await form.getByRole('button',{name:areaLabel,exact:true}).click();
   assert.equal(await savedStreet.inputValue(),'خورمكسر مبنى 9');
   await form.getByRole('button',{name:alternateAreaLabel,exact:true}).click();
   await expect(savedStreet).toHaveValue('',{timeout:5000});
   assert.ok(await form.getByRole('button',{name:'حفظ التعديلات',exact:true}).isDisabled());
   await form.getByRole('button',{name:'إلغاء التعديل',exact:true}).click();
   await form.waitFor({state:'hidden'});
   await homeCard.getByRole('button',{name:'تعديل',exact:true}).click();
   await homeCard.getByTestId('address-form').waitFor();
   await form.getByLabel('تسمية العنوان').fill('المنزل الرئيسي');
   const update=buyer.waitForResponse(r=>new URL(r.url()).pathname.startsWith('/me/addresses/')&&r.request().method()==='PUT');
   await form.getByRole('button',{name:'حفظ التعديلات',exact:true}).click();
   const updated=await update;
   assert.equal(updated.status(),200);
   assert.equal((await updated.json()).label,'المنزل الرئيسي');
   await homeCard.getByText('المنزل الرئيسي',{exact:true}).waitFor();

   // One-tap saved address fill at checkout.
   await coverage.checkpoint(buyer);await buyer.goto(url+'/store/'+review.storeId);
   await buyer.getByTestId('market-offer-'+review.items[0].itemId).getByRole('button',{name:/^إضافة /}).click();
   await buyer.getByTestId('checkout-handover-choice').getByRole('button',{name:'كابتن بثواني',exact:true}).click();
   const savedPicker=buyer.getByTestId('checkout-saved-addresses');
   await savedPicker.waitFor();
   await savedPicker.getByRole('button',{name:new RegExp('^العمل \\(')}).click();
   const checkoutArea=buyer.getByTestId('checkout-handover-choice');
   const street=checkoutArea.getByLabel('عنوان التوصيل',{exact:true});
   const confirm=buyer.getByRole('button',{name:'تأكيد الطلب',exact:true});
   // A saved address changed in another session must be reviewed again.
   const updateSaved=async(item,address)=>buyer.evaluate(async({item,address})=>{
    const me=await fetch('/me');
    const context=me.headers.get('X-Merchant-Context');
    const response=await fetch('/me/addresses/'+item.id,{method:'PUT',
     headers:{'Content-Type':'application/json','X-Merchant-Context':context},
     body:JSON.stringify({label:item.label,serviceAreaId:item.serviceAreaId,address,
      recipientName:item.recipientName,latitude:item.latitude,longitude:item.longitude,
      isDefault:item.isDefault,revision:item.revision})});
    return {status:response.status,data:await response.json()};
   },{item,address});
   const changed=await updateSaved(addr2,'عنوان محدث للاختبار');
   assert.equal(changed.status,200);
   await savedPicker.getByRole('button',{name:'تحديث العناوين المحفوظة',exact:true}).click();
   await checkoutArea.getByRole('alert').filter({hasText:'تغيّر العنوان المحفوظ'}).waitFor();
   assert.ok(await confirm.isDisabled());
   await checkoutArea.getByRole('button',{name:'استخدام البيانات يدويًا',exact:true}).click();
   await checkoutArea.getByRole('alert').filter({hasText:'تغيّر العنوان المحفوظ'}).waitFor({state:'hidden'});
   await savedPicker.getByRole('button',{name:/^العمل /}).click();
   const restored=await updateSaved(changed.data,addr2.address);
   assert.equal(restored.status,200);
   const restoredRead=buyer.waitForResponse(r=>new URL(r.url()).pathname==='/me/addresses'&&r.request().method()==='GET'&&r.status()===200);
   await savedPicker.getByRole('button',{name:'تحديث العناوين المحفوظة',exact:true}).click();
   await restoredRead;
   await checkoutArea.getByRole('alert').filter({hasText:'تغيّر العنوان المحفوظ'}).waitFor();
   await savedPicker.getByRole('button',{name:/^العمل /}).click();
   await checkoutArea.getByRole('alert').filter({hasText:'تغيّر العنوان المحفوظ'}).waitFor({state:'hidden'});
   await checkoutArea.getByRole('button',{name:areaLabel,exact:true}).click();
   assert.equal(await street.inputValue(),'خورمكسر مبنى 9');
   await checkoutArea.getByRole('button',{name:alternateAreaLabel,exact:true}).click();
   await expect(street).toHaveValue('',{timeout:5000});
   assert.ok(await confirm.isDisabled());
   assert.equal(await checkoutArea.getByLabel('اسم المستلم',{exact:true}).inputValue(),'سارة علي');
   await savedPicker.getByRole('button',{name:/^العمل /}).click();
   await expect(street).toHaveValue('خورمكسر مبنى 9',{timeout:5000});
   await expect(confirm).toBeEnabled({timeout:5000});
   const refreshStore=buyer.getByRole('button',{name:'تحديث المتجر والعروض',exact:true});
   const storePath=`/public/stores/${review.storeId}`;
   const storeRead=r=>new URL(r.url()).pathname===storePath&&r.status()===200;
   const refreshCoverage=async()=>{
    const loaded=buyer.waitForResponse(storeRead);
    await refreshStore.click();
    await loaded;
    await buyer.getByText('جارٍ تحديث المتجر والعروض. انتظر قبل تأكيد الطلب.',{exact:true}).waitFor({state:'hidden'});
   };
   let releaseStoreRead;
   const storeGate=new Promise(resolve=>{releaseStoreRead=resolve});
   await buyer.route(u=>u.pathname===storePath,async route=>{
    await storeGate;
    await route.continue();
   },{times:1});
   const loadedStore=buyer.waitForResponse(storeRead);
   await refreshStore.click();
   try{
    await buyer.getByText('جارٍ تحديث المتجر والعروض. انتظر قبل تأكيد الطلب.',{exact:true}).waitFor({timeout:5000});
    assert.ok(await confirm.isDisabled());
   }finally{releaseStoreRead()}
   await loadedStore;
   await confirm.waitFor();
   await street.waitFor({timeout:5000});
   assert.equal(await street.inputValue(),'خورمكسر مبنى 9','refreshing the same coverage must preserve the checkout street');
   assert.equal(await checkoutArea.getByLabel('اسم المستلم',{exact:true}).inputValue(),'سارة علي');
   const merchant=await open('merchant',merchantLogin);
   await merchant.getByText(storeName,{exact:true}).first().waitFor();
   const availabilityURL=`${url}/stores/${review.storeId}/availability?includeServiceAreas=true&includeDeliverySources=true`;
   const availabilityResponse=await merchant.context().request.get(availabilityURL);
   assert.equal(availabilityResponse.status(),200);
   const existing=await availabilityResponse.json();
   const ids=existing.serviceAreas.map(area=>area.serviceAreaId);
   assert.ok(ids.includes(addr2.serviceAreaId)&&ids.length===2);
   const {acceptingOrders,pauseReason,pickupEnabled,deliveryEnabled,storeDeliveryEnabled,platformDeliveryEnabled}=existing;
   const updateCoverage=(serviceAreaIds,revision)=>merchant.evaluate(async({url,data})=>{
    const response=await fetch(url,{method:'PUT',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});
    return {status:response.status,revision:(await response.json()).revision};
   },{url:availabilityURL,data:{acceptingOrders,pauseReason,pickupEnabled,deliveryEnabled,storeDeliveryEnabled,platformDeliveryEnabled,serviceAreaIds,revision}});
   const shortened=await updateCoverage(ids.filter(id=>id!==addr2.serviceAreaId),existing.revision);
   assert.equal(shortened.status,200);
   await refreshCoverage();
   await checkoutArea.getByRole('button',{name:areaLabel,exact:true}).waitFor({state:'hidden'});
   assert.equal(await street.inputValue(),'','a remaining area must not inherit another area’s street');
   assert.equal(await checkoutArea.getByLabel('اسم المستلم',{exact:true}).inputValue(),'سارة علي');
   assert.ok(await confirm.isDisabled());
   assert.ok(await savedPicker.getByRole('button',{name:/^العمل — خارج نطاق المتجر/}).isDisabled());
   assert.equal((await updateCoverage(ids,shortened.revision)).status,200);
   await refreshCoverage();
   await savedPicker.getByRole('button',{name:/^العمل \(/}).click();
   assert.ok(await confirm.isEnabled());
   console.log('PASS Store refresh preserves the chosen address only while its service area remains eligible');
   const orderRes=buyer.waitForResponse(r=>new URL(r.url()).pathname==='/orders'&&r.request().method()==='POST');
   await buyer.getByRole('button',{name:'تأكيد الطلب',exact:true}).click();
   const orderResp=await orderRes;
   assert.equal(orderResp.status(),200,'saved address checkout status');
   const order=await orderResp.json();
   assert.equal(order.deliveryDestination.serviceAreaId,addr2.serviceAreaId);
   assert.equal(order.deliveryDestination.address,'خورمكسر مبنى 9');
   assert.equal(order.deliveryDestination.recipientName,'سارة علي');
   assert.equal(order.deliveryDestination.latitude,15.3);
   assert.equal(order.deliveryDestination.longitude,44.2);
   const submitted=orderResp.request().postDataJSON();
   assert.equal(submitted.savedAddressId,addr2.id,'checkout binds the explicitly selected address');
   const fetchOrder=async(path,body,pin=true)=>buyer.evaluate(async({path,body,pin})=>{
    const headers={'Content-Type':'application/json',...(pin?{'X-BTHWANI-Delivery-Pin':'v1'}:{})};
    const response=await fetch(path,{method:body?'POST':'GET',headers,...(body?{body:JSON.stringify(body)}:{})});
    return {status:response.status,data:response.ok?await response.json():null};
   },{path,body,pin});
   const conflicting=await fetchOrder('/orders',{
    ...submitted,deliveryDestination:{...submitted.deliveryDestination,longitude:44.3}
   });
   assert.equal(conflicting.status,409,'a changed pin must not replay the original checkout');
   assert.equal((await fetchOrder('/orders',{...submitted,savedAddressId:undefined})).status,409,
    'a retry cannot remove the saved address selection');
   const missing=await fetchOrder('/orders',{...submitted,requestId:crypto.randomUUID(),savedAddressId:9007199254740991});
   assert.equal(missing.status,409,'an unknown saved address cannot be bound');
   const legacy=await fetchOrder('/orders/'+order.id,undefined,false);
   assert.equal(legacy.status,200);
   assert.equal(legacy.data.deliveryDestination.latitude,undefined,'legacy readers omit the pin');

   const direct=buyer.getByRole('button',{name:`عرض إيصال الطلب رقم ${order.id}`,exact:true});
   await direct.click();
   const confirmedReceipt=buyer.getByTestId('customer-order-receipt');
   await confirmedReceipt.getByText(`طلب رقم ${order.id}`,{exact:true}).waitFor();
   await confirmedReceipt.getByText(/خورمكسر مبنى 9/).waitFor();
   await buyer.getByRole('button',{name:'العودة إلى طلباتي',exact:true}).click();
   await buyer.waitForURL(u=>!u.searchParams.has('order'));

   // Delete the saved address and verify committed order keeps its destination snapshot.
   await buyer.getByRole('button',{name:'حسابي',exact:true}).click();
   const addrCard=panel.getByTestId('saved-address-'+addr2.id);
   await addrCard.getByRole('button',{name:'حذف',exact:true}).click();
   const delRes=buyer.waitForResponse(r=>new URL(r.url()).pathname==='/me/addresses/'+addr2.id&&r.request().method()==='DELETE');
   await addrCard.getByRole('button',{name:'تأكيد الحذف',exact:true}).click();
   assert.equal((await delRes).status(),204);
   const durable=await fetchOrder('/orders/'+order.id);
   assert.equal(durable.status,200);
   assert.equal(durable.data.deliveryDestination.longitude,44.2);
   await panel.getByText('عناويني المحفوظة (1)',{exact:true}).waitFor();
   await buyer.getByRole('button',{name:'طلباتي',exact:true}).click();
   const orderCard=buyer.getByText('طلب رقم '+order.id,{exact:true}).locator('..');
   await orderCard.getByText(/خورمكسر مبنى 9/).waitFor();
   assert.ok(await buyer.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   await buyer.setViewportSize({width:1280,height:800});
   assert.ok(await buyer.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   console.log('PASS Customer saved address isolation, area change confirmation, one-tap checkout and snapshot preservation');
   return;
  }
  let courier=await open('captain',captain);
  const buyer=await open('customer',customer,process.argv[2]==='platform'?'market':'orders');
  if(process.argv[2]==='platform'){
   const source='جهة التوصيل: كابتن بثواني';
   const saved=buyer.getByText('محاولة شراء محفوظة',{exact:true}).locator('..');
   await saved.getByText(source,{exact:true}).waitFor();
   const submitted=buyer.waitForResponse(r=>r.url()===url+'/orders'&&r.request().method()==='POST');
   await saved.getByText('متابعة الحجز السابق',{exact:true}).click();
   const response=await submitted;
   assert.equal(response.status(),200);
   assert.deepEqual(response.request().postDataJSON(),review);
   const order=await response.json();
   assert.equal(order.deliverySource,'bthwani');
   await coverage.checkpoint(buyer);await buyer.goto(url+'/?orders=1');
   const card=buyer.getByText('طلب رقم '+order.id,{exact:true}).locator('..');
   await card.getByText(source,{exact:true}).waitFor();
   await card.getByText('الدفع بالمحفظة',{exact:true}).click();
   await card.getByRole('button',{name:/^تأكيد حجز /}).click();
   await card.getByText('المبلغ محجوز في المحفظة',{exact:true}).waitFor();
   const merchantContext=await browser.newContext();
   const merchant=await merchantContext.newPage();
   const merchantRoot=path.resolve(process.env.BTHWANI_WORKTREE,'apps/merchant/dist');
   await merchant.route(url+'/**',route=>{
    const pathname=new URL(route.request().url()).pathname;
    if(pathname==='/')return route.fulfill({path:path.join(merchantRoot,'index.html')});
    if(pathname.startsWith('/_expo/')||pathname.startsWith('/assets/')){
     const file=path.resolve(merchantRoot,'.'+pathname);
     assert.ok(file.startsWith(merchantRoot+path.sep));
     return route.fulfill({path:file});
    }
    return route.continue();
   });
   await coverage.start(merchant,'merchant',url);
   await merchant.goto(url);
   await verifyBrandFont(merchant,'merchant');
   await merchant.getByLabel('البريد الإلكتروني').fill(merchantLogin[0]);
   await merchant.getByLabel('كلمة المرور').fill(merchantLogin[1]);
   await merchant.getByText('دخول',{exact:true}).click();
   await openMerchantOrders(merchant);
   const merchantCard=merchant.getByText(new RegExp('طلب #'+order.id+' —')).locator('..');
   await merchantCard.getByText('جهة التوصيل: كابتن بثواني',{exact:true}).waitFor();
   const transition=async(action,label)=>{
    const response=merchant.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+order.storeId+'/orders/'+order.id+'/transition'&&r.request().method()==='POST');
    await merchantCard.getByRole('button',{name:label,exact:true}).click();
    const result=await response;
    assert.equal(result.status(),200);
    assert.equal(result.request().postDataJSON().action,action);
    assert.equal((await result.json()).deliverySource,'bthwani');
   };
   await merchantOrderRecovery(merchant,order);
   const storeOrdersPath=`/stores/${order.storeId}/orders`;
   const merchantPage=u=>u.origin===url&&u.pathname===storeOrdersPath+'/page';
   const markReadyPath=storeOrdersPath+`/${order.id}/transition`;
   const refreshMerchant=merchant.getByRole('button',{name:'تحديث الطلبات والتوصيل',exact:true});
   let preparationWrites=0;
   await merchant.route(u=>u.pathname===markReadyPath,async route=>{
    assert.equal(route.request().postDataJSON().action,'mark_ready');
    assert.equal(++preparationWrites,1);
    assert.equal((await route.fetch()).status(),200);
    await merchant.route(merchantPage,read=>
     read.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
    await route.abort();
   },{times:1});
   await merchantCard.getByRole('button',{name:'تجهيز الطلب',exact:true}).click();
   await merchant.getByText('لم يتأكد الرد على الإجراء. حدّث الطلبات للتحقق قبل تكراره.',{exact:true}).waitFor();
   assert.equal(await merchantCard.getByRole('button',{name:'تجهيز الطلب',exact:true}).count(),0);
   const readyRead=merchant.waitForResponse(r=>merchantPage(new URL(r.url()))&&r.request().method()==='GET'&&r.status()===200);
   await refreshMerchant.click();
   assert.equal((await (await readyRead).json()).items.find(row=>row.id===order.id)?.status,'ready');
   assert.equal(preparationWrites,1);
   console.log('PASS Merchant retries only reads after a lost preparation response and failed readback');
   await buyer.getByText('تحديث الآن',{exact:true}).click();
   await card.getByText('طلب توصيل بعد الدفع',{exact:true}).click();
   await card.getByText('بانتظار كابتن',{exact:true}).waitFor();
   await courier.getByText('تحديث الآن',{exact:true}).click();
   await courier.getByText(/متجر رقم .*كابتن بثواني/).waitFor();
   await courier.getByText(/منطقة التوصيل:/).waitFor();
   assert.equal(await courier.getByText('نقطة التسليم',{exact:true}).count(),0);
   assert.equal(await courier.getByText('نقطة الاستلام',{exact:true}).count(),0);
   const claimResponse=courier.waitForResponse(r=>new URL(r.url()).pathname===`/orders/${order.id}/delivery`&&r.request().method()==='POST');
   await courier.getByText('قبول المهمة',{exact:true}).click();
   assert.equal((await claimResponse).status(),200,'platform claim must pass assignment and finance eligibility');
   await courier.getByText('نقطة التسليم',{exact:true}).waitFor();
   await courier.getByText('نقطة الاستلام',{exact:true}).waitFor();
   await courier.getByText('أكّد موقع الاستلام مع المتجر.',{exact:true}).waitFor();
   await merchant.getByText('تحديث الطلبات والتوصيل',{exact:true}).click();
   const reoffer=merchantCard.getByRole('button',{name:'إعادة عرض المهمة',exact:true});
   const reofferOrders=`/stores/${order.storeId}/orders`;
   await reoffer.click();
   await merchantCard.getByRole('button',{name:'تأكيد إلغاء الإسناد',exact:true}).waitFor();
   await merchantCard.getByRole('button',{name:'رجوع',exact:true}).click();
   const assigned=await merchant.context().request.get(url+reofferOrders);
   assert.equal(assigned.status(),200);
   assert.equal((await assigned.json()).find(row=>row.id===order.id)?.deliveryStatus,'assigned');
   console.log('PASS dismissed Merchant reassignment keeps the same assigned Captain');
   const firstCaptain=courier;
   let reofferWrites=0;
   const countReoffer=request=>{
    if(new URL(request.url()).pathname===markReadyPath&&request.method()==='POST'&&request.postDataJSON().action==='reoffer')reofferWrites++;
   };
   merchant.on('request',countReoffer);
   await merchant.route(u=>u.pathname===markReadyPath,async route=>{
    assert.equal(route.request().postDataJSON().action,'reoffer');
    const response=await route.fetch();
    assert.equal(response.status(),200);
    assert.equal((await response.json()).deliveryStatus,'offered');
    await route.abort();
   },{times:1});
   await reoffer.click();
   await merchantCard.getByRole('button',{name:'تأكيد إلغاء الإسناد',exact:true}).click();
   await merchant.getByText('المهمة معروضة مجددًا. بانتظار قبول كابتن.',{exact:true}).waitFor({timeout:8000});
   await merchantCard.getByText('بانتظار قبول كابتن',{exact:true}).waitFor();
   assert.equal(await reoffer.count(),0);
   await firstCaptain.getByText('تحديث الآن',{exact:true}).click();
   await firstCaptain.getByText(/منطقة التوصيل:/).waitFor();
   assert.equal(await firstCaptain.getByText('نقطة التسليم',{exact:true}).count(),0);
   courier=await open('captain',standbyCaptain);
   await courier.getByText(/منطقة التوصيل:/).waitFor();
   assert.equal(await courier.getByText('نقطة التسليم',{exact:true}).count(),0);
   const replacementClaim=courier.waitForResponse(r=>new URL(r.url()).pathname===`/orders/${order.id}/delivery`&&r.request().method()==='POST');
   await courier.getByText('قبول المهمة',{exact:true}).click();
   assert.equal((await replacementClaim).status(),200,'replacement Captain must pass assignment and finance eligibility');
   await courier.getByText('نقطة التسليم',{exact:true}).waitFor();
   await firstCaptain.getByText('تحديث الآن',{exact:true}).click();
   await firstCaptain.getByText('لا توجد مهام أو عروض الآن',{exact:true}).waitFor();
   assert.equal(await firstCaptain.getByText('نقطة التسليم',{exact:true}).count(),0);
   await refreshMerchant.click();
   await merchantCard.getByRole('button',{name:'السماح بالاستلام',exact:true}).waitFor();
   assert.equal(reofferWrites,1);
   merchant.off('request',countReoffer);
   console.log('PASS lost Merchant reoffer reply recovers one offer and a new Captain without retaining private destination');
   const openDecline=courier.getByRole('button',{name:'لا أستطيع استلام الطلب',exact:true});
   await openDecline.click();
   let releaseRead,declineSent=false;
   const readAllowed=new Promise(resolve=>{releaseRead=resolve;});
   const tasksPath=u=>u.origin===url&&u.pathname==='/orders/deliveries';
   const mutationPath=url+'/orders/'+order.id+'/delivery';
   const pauseRead=async route=>{
    if(declineSent)await readAllowed;
    await route.continue();
   };
   const authorizeFirst=async route=>{
    assert.equal(route.request().postDataJSON().action,'decline');
    declineSent=true;
    await transition('authorize','السماح بالاستلام');
    await route.continue();
   };
   await courier.route(tasksPath,pauseRead);
   await courier.route(mutationPath,authorizeFirst,{times:1});
   try{
    const conflict=courier.waitForResponse(r=>r.url()===mutationPath&&r.request().method()==='POST');
    await courier.getByRole('button',{name:'تأكيد ترك المهمة',exact:true}).click();
    assert.equal((await conflict).status(),409);
    await courier.getByRole('alert').filter({hasText:'تغيّرت حالة المهمة أو لم تعد متاحة. راجع القائمة المحدّثة قبل إعادة المحاولة.'}).waitFor();
    assert.equal(await openDecline.count(),0);
    assert.equal(await courier.getByRole('button',{name:'تأكيد ترك المهمة',exact:true}).count(),0);
    assert.equal(await courier.getByText('نقطة التسليم',{exact:true}).count(),0);
   }finally{
    releaseRead();
    await courier.unroute(tasksPath,pauseRead);
   }
   await merchantCard.getByRole('button',{name:'إلغاء إذن الاستلام',exact:true}).click();
   await merchantCard.getByRole('button',{name:'أؤكد أن الشحنة في المتجر',exact:true}).waitFor();
   await merchantCard.getByRole('button',{name:'رجوع',exact:true}).click();
   const authorized=await merchant.context().request.get(url+reofferOrders);
   assert.equal(authorized.status(),200);
   assert.equal((await authorized.json()).find(row=>row.id===order.id)?.deliveryStatus,'authorized');
   console.log('PASS dismissed authorization withdrawal preserves the authorized handover');
   await courier.getByText('استلمت الطلب من المتجر',{exact:true}).click();
   await courier.getByText('عرض رمز التسليم',{exact:true}).click();
   await courier.getByText(/متجر رقم .*كابتن بثواني/).waitFor();
   const proof=await courier.getByText(/^[0-9a-f]{8}$/).innerText();
   await buyer.getByText('تحديث الآن',{exact:true}).click();
   await card.getByLabel('رمز التسليم').fill(proof.toUpperCase().replace(/[0-9]/g,d=>'٠١٢٣٤٥٦٧٨٩'[Number(d)]));
   const receiptCommand=buyer.waitForResponse(r=>r.url().endsWith('/delivery')&&r.request().method()==='POST'&&r.request().postDataJSON().action==='receive');
   await card.getByText('تأكيد استلام الطلب',{exact:true}).click();
   const acceptedProof=await receiptCommand;
   assert.equal(acceptedProof.status(),200);
   assert.equal(acceptedProof.request().postDataJSON().handoffCode,proof);
   await card.getByText('تم التسليم',{exact:true}).waitFor();
   await courier.getByText('تحديث الآن',{exact:true}).click();
   await courier.getByText('لا توجد مهام أو عروض الآن',{exact:true}).waitFor();
   for(const page of [buyer,courier])assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   console.log('PASS platform delivery from recovered checkout through Captain claim, pickup and Customer proof');
   return;
  }
  if(process.argv[2]==='decline'){
   const destination=courier.getByText(/Synthetic carrier street/);
   const declineStart=courier.getByRole('button',{name:'لا أستطيع استلام الطلب',exact:true});
   await destination.waitFor();
   await declineStart.waitFor();

   // Fail a background poll without using the refresh button, which already
   // clears the board. The next poll uses the actual qualifying task read.
   const tasks=r=>new URL(r.url()).pathname==='/orders/deliveries';
   const outage=courier.waitForResponse(r=>tasks(r)&&r.status()===503,{timeout:30000});
   await courier.route(r=>r.pathname==='/orders/deliveries',route=>
    route.fulfill({status:503,contentType:'application/json',body:'{}'}),{times:1});
   await outage;
   const warning=courier.getByRole('alert').filter({hasText:'تعذّر تحديث البيانات مؤقتًا. ستُعاد المحاولة تلقائيًا.'});
   await warning.waitFor();
   assert.equal(await destination.count(),0);
   assert.equal(await declineStart.count(),0);
   const resumed=await courier.waitForResponse(r=>tasks(r)&&r.status()===200,{timeout:30000});
   assert.ok((await resumed.json()).some(task=>task.stage==='assigned'));
   await destination.waitFor();
   await warning.waitFor({state:'detached'});

   await declineStart.click();
   let writes=0,committed;
   await courier.route(r=>r.pathname.endsWith('/delivery'),async route=>{
    if(route.request().method()!=='POST')return route.continue();
    assert.equal(route.request().postDataJSON().action,'decline');
    assert.equal(++writes,1,'a lost response must not replay the decline');
    committed=(await route.fetch()).status();
    await route.abort();
   });
   const lost=courier.waitForEvent('requestfailed',{predicate:r=>r.url().endsWith('/delivery')&&r.method()==='POST'});
   await courier.getByRole('button',{name:'تأكيد ترك المهمة',exact:true}).click();
   await lost;
   assert.equal(committed,200);
   await courier.getByText('لا توجد مهام أو عروض الآن',{exact:true}).waitFor();
   assert.equal(await destination.count(),0);
   await coverage.checkpoint(courier);await courier.reload();
   await courier.getByText('لا توجد مهام أو عروض الآن',{exact:true}).waitFor();
   assert.equal(writes,1);
   console.log('PASS Captain hides stale assignment through outage, then reconciles a committed decline without replay');
   return;
  }
  if(process.argv[2]==='renew'||process.argv[2]==='renew-pickup'){
   await courier.getByText('لا توجد مهام أو عروض الآن',{exact:true}).waitFor();
   await buyer.getByText('إعادة طلب التوصيل',{exact:true}).click();
   await buyer.getByText('بانتظار كابتن',{exact:true}).waitFor();
   await courier.getByText('تحديث الآن',{exact:true}).click();
   await courier.getByText(/^متجر رقم [0-9]+ · كابتن المتجر$/).waitFor();
   await courier.getByText(/متبقي للقبول [0-9]+ ثانية/).waitFor();
   await courier.getByText(/منطقة التوصيل:/).waitFor();
   assert.equal(await courier.getByText(/Synthetic carrier street/).count(),0);
   assert.equal(await courier.getByText(/Synthetic Customer/).count(),0);
   await courier.getByText('قبول المهمة',{exact:true}).waitFor();
   const countdown=courier.getByText(/متبقي للقبول [0-9]+ ثانية/);
   const starting=Number((await countdown.innerText()).match(/[0-9]+/)[0]);
   // Only the Captain's wall clock moves. Server deadlines and elapsed time
   // continue normally; an offer must neither disappear nor gain an hour.
   await courier.evaluate(()=>{const realNow=Date.now.bind(Date);Date.now=()=>realNow()+3600000});
   const decreasing=Array.from({length:5},(_,i)=>starting-i-1).join('|');
   await courier.getByText(new RegExp(`^متبقي للقبول (${decreasing}) ثانية$`)).waitFor({timeout:6000});
   assert.equal(await courier.getByText('قبول المهمة',{exact:true}).count(),1);
   console.log('PASS Captain offer countdown survives wall-clock adjustment without hiding or extending the offer');
   if(process.argv[2]==='renew-pickup'){
    await courier.getByText('قبول المهمة',{exact:true}).click();
    await courier.getByText('نقطة الاستلام',{exact:true}).waitFor();
    await courier.getByText('أكّد موقع الاستلام مع المتجر.',{exact:true}).waitFor();
    assert.equal(await courier.getByText('لم يُسجّل عنوان الاستلام. أكّد الموقع مع المتجر.',{exact:true}).count(),0);
    console.log('PASS assigned Captain sees the recorded Store pickup location');
   }
   await logoutWorkspace(buyer,'customer');
   await logoutWorkspace(courier,'captain');
   return;
  }
  const optIn=courier.getByRole('button',{name:'تفعيل التوفر',exact:true});
  await optIn.click();
  await courier.getByRole('button',{name:'15 دقيقة',exact:true}).click();
  await courier.getByRole('button',{name:'إيقاف',exact:true}).click();
  await courier.getByText('استقبال العروض متوقف',{exact:true}).waitFor();
  await courier.getByText(/^متجر رقم [0-9]+ · كابتن المتجر$/).waitFor();
  const show=courier.getByText('عرض رمز التسليم',{exact:true});
  await show.waitFor();
  await courier.getByText('نقطة التسليم',{exact:true}).waitFor();
  await courier.getByText(/Synthetic Customer.*Synthetic carrier street/).waitFor();
  const code=courier.getByText(/^[0-9a-f]{8}$/);
  assert.equal(await code.count(),0);
  await show.click();
  const proof=await code.innerText();
  await courier.getByText('إخفاء الرمز',{exact:true}).click();
  await code.waitFor({state:'hidden'});
  await buyer.getByLabel('رمز التسليم').fill(proof.toUpperCase().replace(/[0-9]/g,d=>'۰۱۲۳۴۵۶۷۸۹'[Number(d)]));
  await buyer.getByText('تأكيد استلام الطلب',{exact:true}).click();
  await buyer.getByText('تم التسليم',{exact:true}).waitFor();
  await courier.getByText('لا توجد مهام أو عروض الآن',{exact:true}).waitFor();
  // A real read cycle loses its wallet response once, hides prior private
  // rows, then revalidates identity and recovers without a manual retry.
  let walletReads=0;
  const walletURL=url+'/wallet';
  const recoverWallet=async route=>{
   assert.equal(route.request().method(),'GET');
   if(++walletReads===1)return route.fulfill({status:503,contentType:'application/json',body:'{}'});
   return route.continue();
  };
  // Observe the existing poll; restarting it could discard the injected failure.
  const failedWallet=buyer.waitForResponse(r=>r.url()===walletURL&&r.status()===503,{timeout:30000});
  await buyer.route(walletURL,recoverWallet);
  await failedWallet;
  const unavailable=buyer.getByText('تعذّر تحديث البيانات مؤقتًا. ستُعاد المحاولة تلقائيًا.',{exact:true});
  await unavailable.waitFor();
  await buyer.getByText('تم التسليم',{exact:true}).waitFor();
  const recoveredWallet=await buyer.waitForResponse(r=>r.url()===walletURL&&r.status()===200,{timeout:30000});
  assert.equal(recoveredWallet.request().method(),'GET');
  await buyer.getByText('تم التسليم',{exact:true}).waitFor();
  await unavailable.waitFor({state:'detached'});
  assert.equal(walletReads,2);
  await buyer.unroute(walletURL,recoverWallet);
  console.log('PASS Customer read-only outage recovery hides private rows and restores authoritative state');
  const click=text=>buyer.getByText(text,{exact:true}).first().click();
  const customerTab=label=>buyer.getByRole('button',{name:label,exact:true}).click();
  const expectWallet=async minor=>{
   await customerTab('حسابي');
   await buyer.getByText(`الرصيد المتاح ${(minor/100).toFixed(2)} YER`,{exact:true}).waitFor();
  };
  assert.ok(review?.storeId && review.item?.id && review.item.title,'checkout requires the published fixture identity');
  assert.equal(review.item.storeId,review.storeId);
  const addOffer=buyer.getByRole('button',{name:'إضافة '+review.item.title,exact:true});
  const reopenStore=()=>buyer.getByTestId(`market-store-${review.storeId}`).getByRole('button',{name:'فتح '+storeName,exact:true}).first().click();
  const expectStore=()=>buyer.waitForURL(u=>u.pathname===`/store/${review.storeId}`);
  await customerTab('الرئيسية');
  await reopenStore();
  await expectStore();
  await coverage.checkpoint(buyer);await buyer.reload();
  await addOffer.click();
  // First lose the command before commit, then lose its committed response.
  // Both failures must retain one exact intent; the third action only reads.
  let intent,committed,submissions=0;
  await buyer.route(url+'/orders',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   submissions++;
   const body=route.request().postDataJSON();
   if(submissions===1){
    assert.equal(body.storeId,review.storeId);
    assert.equal(body.items.length,1);
    assert.equal(body.items[0].itemId,review.item.id);
    intent=body;
    return route.abort();
   }
   assert.equal(submissions,2,'a committed checkout must not be written again');
   assert.deepEqual(body,intent);
   const response=await route.fetch();
   assert.equal(response.status(),200);
   committed=await response.json();
   await route.abort();
  });
  const lostReply=()=>buyer.waitForEvent('requestfailed',{predicate:r=>r.url()===url+'/orders'&&r.method()==='POST'});
  const firstFailure=lostReply();
  await click('تأكيد الطلب');
  await firstFailure;
  assert.ok(intent);
  assert.equal(submissions,1);
  assert.equal(committed,undefined);
  await buyer.getByText('متابعة الحجز السابق',{exact:true}).waitFor();
  // A complete page reload loses all React memory. The next action must use
  // the server-owned attempt, not automatically repeat a command.
  await coverage.checkpoint(buyer);await buyer.reload();
  await buyer.getByText('متابعة الحجز السابق',{exact:true}).waitFor();
  assert.equal(submissions,1);
  await buyer.getByText('محاولة شراء محفوظة',{exact:true}).waitFor();
  const savedPanel=buyer.getByText('محاولة شراء محفوظة',{exact:true}).locator('..');
  await savedPanel.getByText('متابعة الحجز السابق',{exact:true}).waitFor();
  assert.ok(await buyer.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
  // The same page signs out, signs into another linked Person, and signs
  // back into its owner. No in-memory state may grant the other Person access.
  const signIn=async ([email,password])=>{
   await buyer.getByLabel('البريد الإلكتروني').fill(email);
   await buyer.getByLabel('كلمة المرور').fill(password);
   await buyer.getByText('دخول',{exact:true}).click();
   await buyer.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
  };
  await logoutWorkspace(buyer,'customer');
  await savedPanel.waitFor({state:'detached'});
  await signIn(captain);
  await coverage.checkpoint(buyer);await buyer.goto(url);
  await buyer.getByText('المتاجر المتاحة',{exact:true}).waitFor();
  assert.equal(await buyer.getByText('متابعة الحجز السابق',{exact:true}).count(),0);
  assert.equal(submissions,1);
  await logoutWorkspace(buyer,'customer');
  await signIn(customer);
  await coverage.checkpoint(buyer);await buyer.goto(url);
  await buyer.getByText('متابعة الحجز السابق',{exact:true}).waitFor();
  assert.equal(submissions,1);
  console.log('PASS Customer account switch hides durable attempt and relogin restores original review');
  if(process.env.BTHWANI_BROWSER_COVERAGE_DIR){
   await buyer.screenshot({path:path.join(process.env.BTHWANI_BROWSER_COVERAGE_DIR,'checkout-attempt.png')});
  }
  const receiptPath=url+'/orders/requests/'+intent.requestId;
  const observeReceipt=()=>buyer.waitForResponse(r=>r.url()===receiptPath&&r.request().method()==='GET');
  const rejectedResume=async route=>{
   if(route.request().method()!=='POST')return route.fallback();
   assert.deepEqual(route.request().postDataJSON(),intent);
   return route.fulfill({status:409,json:{code:'conflict'}});
  };
  await buyer.route(url+'/orders',rejectedResume);
  const absentBeforeConflict=observeReceipt();
  await click('متابعة الحجز السابق');
  assert.equal((await absentBeforeConflict).status(),404);
  await buyer.getByText('لا يمكن متابعة الحجز بهذه المراجعة. يمكنك إنهاء المحاولة ثم مراجعة طلب جديد.',{exact:true}).waitFor();
  assert.equal(await savedPanel.getByText('متابعة الحجز السابق',{exact:true}).count(),0);
  await savedPanel.getByText('إنهاء المحاولة السابقة',{exact:true}).waitFor();
  assert.equal(submissions,1);
  await buyer.unroute(url+'/orders',rejectedResume);
  await coverage.checkpoint(buyer);await buyer.reload();
  await buyer.getByText('متابعة الحجز السابق',{exact:true}).waitFor();
  console.log('PASS conflicting checkout retry offers explicit recovery without closing the attempt');
  const absent=observeReceipt();
  const secondFailure=lostReply();
  await click('متابعة الحجز السابق');
  assert.equal((await absent).status(),404);
  await secondFailure;
  assert.ok(committed,'the second exact command must have committed before its reply was lost');
  assert.equal(submissions,2);
  await coverage.checkpoint(buyer);await buyer.reload();
  await buyer.getByText('متابعة الحجز السابق',{exact:true}).waitFor();
  assert.equal(submissions,2);
  const closePath=url+'/orders/checkout-attempt/'+intent.requestId+'/close';
  const failCloseBeforeCommit=route=>route.abort();
  await buyer.route(closePath,failCloseBeforeCommit);
  const firstReceipt=observeReceipt();
  const firstCloseFailure=buyer.waitForEvent('requestfailed',{predicate:r=>r.url()===closePath});
  await click('متابعة الحجز السابق');
  assert.equal((await firstReceipt).status(),200);
  await firstCloseFailure;
  await buyer.getByText('تم تسجيل الطلب رقم '+committed.id,{exact:false}).waitFor();
  const active=await buyer.context().request.get(url+'/orders/checkout-attempt?includeHandover=true');
  assert.equal(active.status(),200);
  assert.equal((await active.json()).requestId,intent.requestId);
  assert.equal(submissions,2);
  await buyer.unroute(closePath,failCloseBeforeCommit);
  const receiptResponse=observeReceipt();
  await click('متابعة الحجز السابق');
  const receipt=await receiptResponse;
  assert.equal(receipt.status(),200);
  assert.deepEqual(await receipt.json(),{requestId:intent.requestId,order:committed});
  await buyer.getByText('محاولة شراء محفوظة',{exact:true}).waitFor({state:'hidden'});
  await customerTab('طلباتي');
  const recoveredOrder=buyer.getByText('طلب رقم '+committed.id,{exact:true}).locator('..');
  await recoveredOrder.getByText('غير مدفوع',{exact:true}).waitFor();
  assert.equal(submissions,2);
  console.log('PASS Customer restarts after absent and committed lost replies using one durable reviewed intent and no extra write');
  await recoveredOrder.getByText('الدفع بالمحفظة',{exact:true}).click();
  await recoveredOrder.getByRole('button',{name:'تأكيد حجز 4.50 YER',exact:true}).click();
  await expectWallet(0);
  await customerTab('طلباتي');
  await recoveredOrder.getByRole('button',{name:'إلغاء الطلب',exact:true}).click();
  await recoveredOrder.getByRole('button',{name:'تأكيد الإلغاء',exact:true}).click();
  await expectWallet(450);
  // A validated order is not undone when the separate close response is
  // lost. Do not reload: it would mask stale cart contents in this process.
  await buyer.unroute(url+'/orders');
  await customerTab('الرئيسية');
  assert.equal(committed.storeId,review.storeId);
  await reopenStore();
  await expectStore();
  await addOffer.click();
  await buyer.getByTestId(`cart-line-${committed.items[0].itemId}`).waitFor();
  const isClose=r=>new URL(r.url()).pathname.startsWith('/orders/checkout-attempt/')&&new URL(r.url()).pathname.endsWith('/close')&&r.method()==='POST';
  let closeCalls=0;
  const loseClose=async route=>{
   if(!isClose(route.request()))return route.fallback();
   closeCalls++;
   const result=await route.fetch({maxRedirects:0});
   assert.equal(result.status(),200);
   await route.abort();
  };
  await buyer.route(url+'/orders/checkout-attempt/*/close',loseClose);
  // Observe both writes. A failed attempt save must not be mistaken for a
  // failed order creation, and a rejected click must not leave detached waits.
  const confirmSecond=buyer.getByRole('button',{name:'تأكيد الطلب',exact:true});
  const outcome=await Promise.allSettled([
   confirmSecond.click({timeout:8000}),
   buyer.waitForResponse(r=>new URL(r.url()).pathname==='/orders/checkout-attempt'&&r.request().method()==='PUT',{timeout:10000}),
   buyer.waitForResponse(r=>new URL(r.url()).pathname==='/orders'&&r.request().method()==='POST',{timeout:13000}),
   buyer.waitForEvent('requestfailed',{predicate:isClose,timeout:16000}),
  ]);
  const [pressed,savedAttempt,createdOrder,lostClose]=outcome;
  if(pressed.status==='rejected')throw pressed.reason;
  if(savedAttempt.status==='rejected')throw savedAttempt.reason;
  assert.ok(savedAttempt.value.ok(),`Second checkout attempt save returned HTTP ${savedAttempt.value.status()}`);
  if(createdOrder.status==='rejected')throw createdOrder.reason;
  if(lostClose.status==='rejected')throw lostClose.reason;
  const created=createdOrder.value;
  assert.equal(created.status(),200);
  const newOrder=await created.json();
  const sent=created.request().postDataJSON();
  await buyer.getByText('تم تسجيل الطلب رقم '+newOrder.id,{exact:false}).waitFor({timeout:8000});
  const originalOrder=await buyer.context().request.get(url+'/orders/requests/'+sent.requestId);
  assert.equal(originalOrder.status(),200);
  assert.deepEqual(await originalOrder.json(),{requestId:sent.requestId,order:newOrder});
  const remaining=await buyer.context().request.get(url+'/orders/checkout-attempt?includeHandover=true');
  assert.equal(remaining.status(),404);
  assert.equal(closeCalls,1);
  await buyer.unroute(url+'/orders/checkout-attempt/*/close',loseClose);
  await reopenStore();
  await expectStore();
  await addOffer.waitFor();
  assert.equal(await buyer.getByRole('button',{name:'إزالة '+review.item.title+' من السلة',exact:true}).count(),0);
  assert.equal(await buyer.getByText('تأكيد الطلب',{exact:true}).count(),0);
  await customerTab('طلباتي');
  const secondOrder=buyer.getByText('طلب رقم '+newOrder.id,{exact:true}).locator('..');
  await secondOrder.getByText('إلغاء الطلب',{exact:true}).click();
  await secondOrder.getByText('تأكيد الإلغاء',{exact:true}).click();
  await secondOrder.getByText('ملغى',{exact:true}).waitFor();
  await expectWallet(450);
  console.log('PASS Customer keeps confirmed order and clears only its submitted cart after losing the separate close response');
  for(const page of [buyer,courier])
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
  await logoutWorkspace(buyer,'customer');
  await logoutWorkspace(courier,'captain');
 }finally{try { await coverage.finishAll(); } finally { await browser.close(); }}
}
verify().catch(error=>{console.error('Delivery browser check failed',error.stack.split('\n').filter(line=>line.includes('delivery-browser.cjs:')).join('\n'));process.exitCode=1});
