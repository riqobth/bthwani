const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');

async function verify(){
 const [url,[email,password],storeId,paidId,freeId,packId,merchantToken,secondCart]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const root=path.resolve(process.env.BTHWANI_WORKTREE,'apps','customer','dist');
 let stage='launch';
 const coverage=new BrowserCoverage();
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await page.route(url+'/**',route=>{
   const pathname=new URL(route.request().url()).pathname;
   if(pathname==='/')return route.fulfill({path:path.join(root,'index.html')});
   if(pathname.startsWith('/_expo/')||pathname.startsWith('/assets/')){
    const file=path.resolve(root,'.'+pathname);
    assert.ok(file.startsWith(root+path.sep));
    return route.fulfill({path:file});
   }
   return route.continue();
  });
  // Capture each document before navigation discards its JavaScript context.
  const navigate=async target=>{
   await coverage.finishAll();
   await coverage.start(page,'customer',url);
   await page.goto(target);
  };
  stage='reject invalid direct Store and recover from marketplace read failure';
  await navigate(`${url}/?shop=0`);
  await page.getByText('تعذّر عرض المتجر.',{exact:true}).waitFor();
  await page.route(`${url}/public/stores?includeServiceAreas=true`,route=>route.abort(),{times:1});
  await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
  await page.getByText('تعذّر عرض المتاجر.',{exact:true}).waitFor();
  await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).press('Enter');
  await page.getByLabel('البحث في المتاجر').waitFor();
  stage='open direct store';
  await navigate(url+'/?shop='+storeId);
  const signIn=async ([name,secret])=>{
   await page.getByLabel('البريد الإلكتروني').fill(name);
   await page.getByLabel('كلمة المرور').fill(secret);
   await page.getByText('دخول',{exact:true}).click();
   await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
  };
  stage='sign in';
  await signIn([email,password]);
  const free=page.getByTestId('market-offer-'+freeId);
  const paid=page.getByTestId('market-offer-'+paidId);
  stage='verify zero and paid offers';
  await free.getByText('0 YER / piece · المتاح 5',{exact:true}).waitFor();
  await paid.getByText('150 YER / piece · المتاح 5',{exact:true}).waitFor();
  await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
  const add=(row)=>row.getByRole('button',{name:/^إضافة /});
  const confirm=page.getByRole('button',{name:'تأكيد الطلب',exact:true});
  stage='select free offer';
  await add(free).click();
  await page.getByText('الإجمالي 0 YER',{exact:true}).waitFor();
  await page.getByText('هذا الطلب لا يتطلب دفعًا. الاستلام من المتجر.',{exact:true}).waitFor();
  assert.ok(await confirm.isEnabled());
  stage='submit free order';
  const freeResponse=page.waitForResponse(r=>r.url()===url+'/orders'&&r.request().method()==='POST');
  await confirm.click();
  const freeResult=await freeResponse;assert.equal(freeResult.status(),200);
  const freeOrder=await freeResult.json();assert.equal(freeOrder.handoverMethod,'pickup');assert.equal(freeOrder.totalMinor,0);assert.equal(freeOrder.paymentStatus,'not_required');
  assert.deepEqual(freeResult.request().postDataJSON().items.map(i=>[i.itemId,i.quantity,i.expected.priceMinor]),[[freeId,1,0]]);
  // Both free and mixed checkout can remount the screen after navigation.
  // Require authoritative readback and rendered order state, not a transient alert.
  stage='read authoritative free order';
  const freeCard=page.getByText('طلب رقم '+freeOrder.id,{exact:true}).locator('..');
  await freeCard.getByText('لا يتطلب دفعًا · الاستلام من المتجر',{exact:true}).waitFor();
  await freeCard.getByText('بانتظار قبول المتجر',{exact:true}).waitFor();
  const freeDetail=await page.request.get(url+'/orders/'+freeOrder.id);
  assert.equal(freeDetail.status(),200);
  assert.deepEqual(await freeDetail.json(),freeOrder);
  assert.equal(await freeCard.getByText('الدفع بالمحفظة',{exact:true}).count(),0);
  stage='cancel free order';
  await freeCard.getByText('إلغاء الطلب',{exact:true}).click();
  const cancellation=page.waitForResponse(r=>r.url()===url+'/orders/'+freeOrder.id+'/cancel'&&r.request().method()==='POST');
  await freeCard.getByText('تأكيد الإلغاء',{exact:true}).click();
  const cancelled=await cancellation;
  assert.equal(cancelled.status(),200);
  const cancelledOrder=await cancelled.json();
  assert.equal(cancelledOrder.id,freeOrder.id);
  assert.equal(cancelledOrder.status,'cancelled');
  assert.equal(cancelledOrder.paymentStatus,'not_required');
  stage='confirm authoritative cancellation';
  await freeCard.getByText('ملغى',{exact:true}).waitFor();
  assert.equal(await freeCard.getByText('إلغاء الطلب',{exact:true}).count(),0);
  const cancelledDetail=await page.request.get(url+'/orders/'+freeOrder.id);
  assert.equal(cancelledDetail.status(),200);
  assert.deepEqual(await cancelledDetail.json(),cancelledOrder);
  stage='reopen store after cancellation';
  await navigate(url+'/?shop='+storeId);
  await free.getByText('0 YER / piece · المتاح 5',{exact:true}).waitFor();
  await add(free).click();
  stage='select mixed offers';
  await add(paid).click();
  await page.getByText('الإجمالي 150 YER',{exact:true}).waitFor();
  assert.ok(await confirm.isEnabled());
  const linePrice=(id,price,total)=>page.getByTestId('cart-line-'+id).getByText(
   `سعر الوحدة \u2066${price} YER\u2069 · المجموع \u2066${total} YER\u2069`,{exact:true});
  await linePrice(freeId,0,0).waitFor();
  await linePrice(paidId,150,150).waitFor();
  stage='submit mixed order';
  const response=page.waitForResponse(r=>r.url()===url+'/orders'&&r.request().method()==='POST');
  await confirm.click();
  const result=await response;
  assert.equal(result.status(),200);
  const body=result.request().postDataJSON();
  assert.deepEqual(body.items.map(i=>[i.itemId,i.quantity,i.expected.priceMinor]).sort((a,b)=>a[0]-b[0]),[[paidId,1,150],[freeId,1,0]].sort((a,b)=>a[0]-b[0]));
  const order=await result.json();
  assert.equal(order.totalMinor,150);
  assert.equal(order.paymentStatus,'unpaid');
  // Checkout returns to the marketplace and may remount the screen. A
  // transient alert is not the durable confirmation of the committed order.
  stage='read authoritative mixed order';
  const mixedCard=page.getByText('طلب رقم '+order.id,{exact:true}).locator('..');
  await mixedCard.getByText('غير مدفوع',{exact:true}).waitFor();
  await mixedCard.getByText('بانتظار قبول المتجر',{exact:true}).waitFor();
  await mixedCard.getByText(/الإجمالي\s*\u2066150 YER\u2069/).waitFor();
  await mixedCard.getByText('الدفع بالمحفظة',{exact:true}).waitFor();
  console.log('PASS actual Customer free pickup cancellation and mixed checkout');
  if(packId!==undefined&&packId!==null){
   stage='buy exact fixed measurement packs';
   await navigate(url+'/?shop='+storeId);
   const pack=page.getByTestId('market-offer-'+packId);
   await pack.getByText('300 YER / عبوة 250 غ · المتاح 8',{exact:true}).waitFor();
   stage='verify fixed-pack quantity input';
   const quantity=pack.getByLabel('كمية Synthetic fixed mass pack',{exact:true});
   const packWrites=[];
   page.on('request',r=>{if(r.url()===url+'/orders'&&r.method()==='POST')packWrites.push(r)});
   for(const invalid of ['','1.5','1e2','9','10001']){
    await quantity.fill(invalid);
    assert.equal(await quantity.inputValue(),invalid);
    assert.equal(await page.getByTestId('cart-line-'+packId).getByText(/سعر الوحدة/).count(),0);
    assert.ok(await confirm.isDisabled());
   }
   await quantity.fill('٣');
   await page.getByText('الإجمالي 900 YER',{exact:true}).waitFor();
   await linePrice(packId,300,900).waitFor();
   stage='reload two independent Store baskets without reserving inventory';
   assert.ok(secondCart);
   const [secondStoreId,secondItemId,otherLogin]=secondCart;
   const secondURL=url+'/?shop='+secondStoreId;
   const secondRow=page.getByTestId('market-offer-'+secondItemId);
   const secondLine=page.getByLabel('كمية Synthetic second cart item',{exact:true});
   await navigate(secondURL);
   await add(secondRow).click();
   await add(secondRow).click();
   await page.getByText('الإجمالي 74 YER',{exact:true}).waitFor();
   await navigate(url);
   const shortcuts=page.getByTestId('store-cart-shortcuts');
   await shortcuts.waitFor();
   assert.equal(await shortcuts.getByRole('button').count(),2);
   await page.getByLabel('البحث في المتاجر').fill('مستحيل مطابقته في اختبار السلة');
   await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
   assert.equal(await shortcuts.getByRole('button').count(),2);
   await shortcuts.getByRole('button',{name:'فتح سلة متجر للنشر',exact:true}).click();
   await page.getByText('الإجمالي 900 YER',{exact:true}).waitFor();
   assert.equal(await quantity.inputValue(),'٣');
   assert.equal(await secondLine.count(),0);
   assert.equal(packWrites.length,0);
   stage='preserve private draft across temporary account read';
   const walletURL=url+'/wallet';
   let releaseWallet;
   const holdWallet=new Promise(resolve=>{releaseWallet=resolve});
   const delayWallet=async route=>{await holdWallet;return route.continue()};
   await page.route(walletURL,delayWallet);
   try{
    const requested=page.waitForRequest(r=>r.url()===walletURL&&r.method()==='GET');
    await page.getByRole('button',{name:'تحديث الآن',exact:true}).click();
    await requested;
    await page.getByText('الإجمالي 900 YER',{exact:true}).waitFor({state:'detached'});
    assert.ok(await quantity.isDisabled());
   }finally{releaseWallet();await page.unroute(walletURL,delayWallet)}
   await page.getByText('الإجمالي 900 YER',{exact:true}).waitFor();
   assert.equal(await quantity.inputValue(),'٣');
   assert.ok(await confirm.isEnabled());
   stage='preserve fixed-pack draft while browsing marketplace';
   await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
   // The deliberately excluding search above remains active across Store navigation.
   await page.getByLabel('البحث في المتاجر').fill('');
   const savedCart=page.getByTestId(`market-store-${storeId}`).getByText('سلة محفوظة أثناء التصفح: 1 أصناف',{exact:true});
   await savedCart.waitFor();
   stage='find saved cart by Store name, activity, city and exact Arabic number';
   const search=page.getByLabel('البحث في المتاجر');
   await search.fill('صَنعاء   بقالة للنشر');
   await savedCart.waitFor();
   await search.fill('صنعاء نشاط غير موجود');
   await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
   assert.equal(await savedCart.count(),0);
   await search.fill(String(storeId).replace(/[0-9]/g,digit=>'٠١٢٣٤٥٦٧٨٩'[Number(digit)]));
   await savedCart.waitFor();
   stage='review fixed-pack after authoritative Merchant price change';
   // A real authorized Merchant update while the Customer browses away.
   const merchantContext=await browser.newContext();
   const headers={'X-Session-Token':merchantToken};
   const itemsURL=url+'/stores/'+storeId+'/items';
   const ownerItems=await merchantContext.request.get(itemsURL,{headers});
   assert.equal(ownerItems.status(),200);
   const initial=(await ownerItems.json()).find(i=>i.id===packId);
   const {title,unit,priceMinor,currency,stockQty,available,revision}=initial;
   const changed=await merchantContext.request.put(itemsURL+'/'+packId,{headers,data:{title,unit,priceMinor:325,currency,stockQty,available,revision}});
   assert.equal(changed.status(),200);
   const updated=await changed.json();
   await savedCart.locator('..').getByRole('button',{name:'تصفّح المتجر',exact:true}).click();
   await pack.getByText('325 YER / عبوة 250 غ · المتاح 8',{exact:true}).waitFor();
   await pack.getByText('تغير العرض.',{exact:false}).waitFor();
   assert.equal(await quantity.inputValue(),'٣');
   assert.ok(await confirm.isDisabled());
   assert.equal(packWrites.length,0);
   await pack.getByRole('button',{name:'اعتماد العرض الحالي — Synthetic fixed mass pack',exact:true}).click();
   await page.getByText('الإجمالي 975 YER',{exact:true}).waitFor();
   stage='review fixed-pack after price restoration';
   // Return the synthetic fixture to its original price and require review again.
   await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
   await savedCart.waitFor();
   const restored=await merchantContext.request.put(itemsURL+'/'+packId,{headers,data:{title,unit,priceMinor,currency,stockQty,available,revision:updated.revision}});
   assert.equal(restored.status(),200);
   await merchantContext.close();
   await savedCart.locator('..').getByRole('button',{name:'تصفّح المتجر',exact:true}).click();
   await pack.getByText('300 YER / عبوة 250 غ · المتاح 8',{exact:true}).waitFor();
   assert.ok(await confirm.isDisabled());
   await pack.getByRole('button',{name:'اعتماد العرض الحالي — Synthetic fixed mass pack',exact:true}).click();
   await page.getByText('الإجمالي 900 YER',{exact:true}).waitFor();
   assert.equal(packWrites.length,0);
   stage='verify rebuilt cart responsive controls and live theme';
   const {themes}=await import('../../../packages/design-tokens/src/index.ts');
   const rgb=hex=>'rgb('+hex.slice(1).match(/../g).map(x=>parseInt(x,16)).join(', ')+')';
   for(const [width,mode] of [[320,'light'],[390,'dark'],[1024,'light']]){
    await page.setViewportSize({width,height:844});
    await page.emulateMedia({colorScheme:mode,reducedMotion:'reduce'});
    const el=await confirm.elementHandle();
    await page.waitForFunction(({el,expected})=>getComputedStyle(el).backgroundColor===expected,{el,expected:rgb(themes[mode].action)});
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth),'horizontal overflow at '+width);
    const box=await quantity.boundingBox();
    assert.ok(box&&box.height>=44&&box.width>=44,'quantity touch target at '+width);
    const cardBounds=await pack.boundingBox();
    for(const name of ['إضافة Synthetic fixed mass pack','إنقاص Synthetic fixed mass pack']){
     const buttonBounds=await pack.getByRole('button',{name,exact:true}).boundingBox();
     assert.ok(buttonBounds&&buttonBounds.width>=44&&buttonBounds.height>=44,'quantity button touch target');
     assert.ok(buttonBounds.x>=cardBounds.x&&buttonBounds.x+buttonBounds.width<=cardBounds.x+cardBounds.width+1,'quantity button contained within card at '+width);
    }
    assert.equal(await quantity.inputValue(),'٣');
    if(process.env.BTHWANI_BROWSER_COVERAGE_DIR){
     await pack.scrollIntoViewIfNeeded();
     await page.screenshot({path:path.join(process.env.BTHWANI_BROWSER_COVERAGE_DIR,'customer-store-'+width+'-'+mode+'.png')});
    }
   }
   await page.setViewportSize({width:390,height:844});
   await page.emulateMedia({colorScheme:'light',reducedMotion:'reduce'});
   await page.getByRole('button',{name:'إفراغ سلة هذا المتجر',exact:true}).click();
   await page.getByRole('button',{name:'تأكيد إفراغ السلة',exact:true}).waitFor();
   assert.equal(await quantity.inputValue(),'٣');
   await page.getByRole('button',{name:'رجوع',exact:true}).click();
   assert.equal(await quantity.inputValue(),'٣');
   assert.ok(await confirm.isEnabled());
   assert.equal(packWrites.length,0);
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   if(process.env.BTHWANI_BROWSER_COVERAGE_DIR){
    await pack.scrollIntoViewIfNeeded();
    await page.screenshot({path:path.join(process.env.BTHWANI_BROWSER_COVERAGE_DIR,'customer-cart-quantity.png')});
   }
   stage='commit reviewed fixed-pack order';
   const response=page.waitForResponse(r=>r.url()===url+'/orders'&&r.request().method()==='POST');
   await confirm.click();
   const result=await response;assert.equal(result.status(),200);
   const order=await result.json();
   assert.deepEqual(order.items,[{itemId:packId,title:'Synthetic fixed mass pack',unit:'عبوة 250 غ',unitPriceMinor:300,quantity:3,lineTotalMinor:900}]);
   assert.equal(order.totalMinor,900);assert.equal(order.paymentStatus,'unpaid');
   const card=page.getByText('طلب رقم '+order.id,{exact:true}).locator('..');
   await card.getByText('بانتظار قبول المتجر',{exact:true}).waitFor();
   const publicItems=await (await page.request.get(url+'/public/stores/'+storeId+'/items')).json();
   assert.equal(publicItems.find(i=>i.id===packId).stockQty,5);
   const cancelResponse=page.waitForResponse(r=>r.url()===url+'/orders/'+order.id+'/cancel'&&r.request().method()==='POST');
   await card.getByText('إلغاء الطلب',{exact:true}).click();
   await card.getByText('تأكيد الإلغاء',{exact:true}).click();
   const cancelled=await cancelResponse;assert.equal(cancelled.status(),200);
   assert.deepEqual((await cancelled.json()).items,order.items);
   await card.getByText('ملغى',{exact:true}).waitFor();
   const restoredItems=await (await page.request.get(url+'/public/stores/'+storeId+'/items')).json();
   assert.equal(restoredItems.find(i=>i.id===packId).stockQty,8);
   stage='retain other Store after purchase and isolate signed-in accounts';
   await navigate(secondURL);
   await page.getByText('الإجمالي 74 YER',{exact:true}).waitFor();
   assert.equal(await secondLine.inputValue(),'2');
   const key='bthwani.customer.cart.v1';
   const old=await page.evaluate(key=>sessionStorage.getItem(key),key);
   assert.ok(old);
   await page.getByText('تسجيل الخروج',{exact:true}).click();
   await page.getByText('دخول',{exact:true}).waitFor();
   assert.equal(await page.evaluate(key=>sessionStorage.getItem(key),key),null);
   // Simulate a still-present checkpoint from an earlier tab/account session.
   await page.evaluate(({key,old})=>sessionStorage.setItem(key,old),{key,old});
   await signIn(otherLogin);
   await add(secondRow).waitFor();
   await page.waitForFunction(key=>sessionStorage.getItem(key)===null,key);
   assert.equal(await page.getByText('الإجمالي 74 YER',{exact:true}).count(),0);
   await page.getByText('تسجيل الخروج',{exact:true}).click();
   await page.getByText('دخول',{exact:true}).waitFor();
   await signIn([email,password]);
   console.log('PASS two Store baskets restore across reload, purchase only clears one, and verified account switch discards a foreign checkpoint');
   stage='verify paused store discovery and checkout guard';
   const authHeaders={'X-Session-Token':merchantToken,'Content-Type':'application/json'};
   const availRes=await fetch(url+'/stores/'+storeId+'/availability',{headers:{'X-Session-Token':merchantToken}});
   assert.equal(availRes.status,200,'GET availability status '+availRes.status);
   const currentAvail=await availRes.json();
   let latestAvail=currentAvail;
   const saveAvailability=async(changes)=>fetch(url+'/stores/'+storeId+'/availability',{method:'PUT',headers:authHeaders,body:JSON.stringify({
    acceptingOrders:latestAvail.acceptingOrders,pauseReason:latestAvail.pauseReason,
    pickupEnabled:latestAvail.pickupEnabled,deliveryEnabled:latestAvail.deliveryEnabled,
    revision:latestAvail.revision,...changes,
   })});
   stage='verify scheduled closure is visible and blocks Customer checkout';
   const closedSchedule=await saveAvailability({scheduleEnabled:true,weeklyHours:[[],[],[],[],[],[],[]]});
   assert.equal(closedSchedule.status,200,'PUT closed schedule status '+closedSchedule.status);
   latestAvail=await closedSchedule.json();
   assert.equal(latestAvail.openNow,false);
   await navigate(url);
   const scheduleSearch=page.getByLabel('البحث في المتاجر');
   await scheduleSearch.fill(String(storeId));
   await page.getByText('خارج ساعات العمل المحددة',{exact:true}).first().waitFor();
   const acceptsNow=page.getByRole('button',{name:'يستقبل الطلبات الآن',exact:true});
   const offersPickup=page.getByRole('button',{name:'يدعم الاستلام',exact:true});
   await offersPickup.click();
   await offersPickup.click();
   assert.equal(await offersPickup.getAttribute('aria-pressed'),'false');
   await offersPickup.click();
   await acceptsNow.press('Enter');
   await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
   assert.equal(await acceptsNow.getAttribute('aria-pressed'),'true');
   const refreshMarket=page.getByRole('button',{name:'تحديث المتاجر',exact:true});
   const marketRead=page.waitForResponse(r=>r.url()===url+'/public/stores?includeServiceAreas=true'&&r.request().method()==='GET');
   await refreshMarket.click();
   assert.equal((await marketRead).status(),200);
   await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
   assert.equal(await offersPickup.getAttribute('aria-pressed'),'true');
   await page.getByRole('button',{name:'إلغاء التصفية',exact:true}).click();
   await page.getByText('خارج ساعات العمل المحددة',{exact:true}).waitFor();
   assert.equal(await scheduleSearch.inputValue(),String(storeId));
   await page.getByText('تصفّح المتجر',{exact:true}).first().click();
   await page.getByText('المتجر خارج ساعات العمل المحددة حاليًا',{exact:true}).waitFor();
   const storeHours=page.getByRole('button',{name:'ساعات العمل الأسبوعية',exact:true});
   assert.equal(await storeHours.getAttribute('aria-expanded'),'false');
   await storeHours.focus();
   await storeHours.press('Enter');
   assert.equal(await storeHours.getAttribute('aria-expanded'),'true');
   await page.getByText('لم تُحدَّد فترات عمل.',{exact:true}).waitFor();
   await add(free).click();
   assert.ok(await confirm.isDisabled());
   stage='verify saved open hours permit checkout and schedule off preserves the hours';
   const allDayHours=Array.from({length:7},()=>[{opensAt:'00:00',closesAt:'24:00'}]);
   const openSchedule=await saveAvailability({scheduleEnabled:true,weeklyHours:allDayHours});
   assert.equal(openSchedule.status,200,'PUT open schedule status '+openSchedule.status);
   latestAvail=await openSchedule.json();
   assert.equal(latestAvail.openNow,true);
   const storeURL=page.url();
   const storeRead=url+'/public/stores/'+storeId+'?includeServiceAreas=true';
   const checkoutWrites=[];
   const trackWrites=request=>{
    const pathname=new URL(request.url()).pathname;
    if((pathname==='/orders'&&request.method()==='POST')||(pathname==='/orders/checkout-attempt'&&request.method()==='PUT'))checkoutWrites.push(pathname);
   };
   page.on('request',trackWrites);
   let releaseRead;
   const holdRead=new Promise(resolve=>{releaseRead=resolve});
   await page.route(storeRead,async route=>{
    await holdRead;
    await route.abort();
   },{times:1});
   const refreshStore=page.getByRole('button',{name:'تحديث المتجر والعروض',exact:true});
   try{
    await refreshStore.click();
    assert.ok(await refreshStore.isDisabled());
    assert.equal(await confirm.count(),0);
   }finally{
    releaseRead();
   }
   await page.getByText('تعذّر عرض المتجر.',{exact:true}).waitFor();
   assert.equal(await confirm.count(),0);
   await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
   await confirm.waitFor();
   assert.equal(page.url(),storeURL);
   assert.equal(await page.getByText('المتجر خارج ساعات العمل المحددة حاليًا',{exact:true}).count(),0);
   assert.ok(await confirm.isEnabled());
   assert.equal(await free.getByRole('textbox',{name:/^كمية /}).inputValue(),'1');
   assert.deepEqual(checkoutWrites,[]);
   page.off('request',trackWrites);
   if(process.env.BTHWANI_BROWSER_COVERAGE_DIR){
    await refreshStore.scrollIntoViewIfNeeded();
    await page.screenshot({path:path.join(process.env.BTHWANI_BROWSER_COVERAGE_DIR,'customer-store-refresh.png')});
   }
   const scheduledCheckout=page.waitForResponse(r=>r.url()===url+'/orders'&&r.request().method()==='POST');
   await confirm.click();
   const scheduledResult=await scheduledCheckout;
   assert.equal(scheduledResult.status(),200);
   const scheduledOrder=await scheduledResult.json();
   const scheduledCard=page.getByText('طلب رقم '+scheduledOrder.id,{exact:true}).locator('..');
   await scheduledCard.getByText('بانتظار قبول المتجر',{exact:true}).waitFor();
   await scheduledCard.getByText('إلغاء الطلب',{exact:true}).click();
   const scheduleCancellation=page.waitForResponse(r=>r.url()===url+'/orders/'+scheduledOrder.id+'/cancel'&&r.request().method()==='POST');
   await scheduledCard.getByText('تأكيد الإلغاء',{exact:true}).click();
   assert.equal((await scheduleCancellation).status(),200);
   stage='show split and overnight Store hours and keep disabled hours hidden';
   const splitHours=[[{opensAt:'22:00',closesAt:'02:00'},{opensAt:'09:00',closesAt:'12:00'}],[],[],[],[],[],[{opensAt:'00:00',closesAt:'24:00'}]];
   const splitSchedule=await saveAvailability({scheduleEnabled:true,weeklyHours:splitHours});
   assert.equal(splitSchedule.status,200);
   latestAvail=await splitSchedule.json();
   await navigate(`${url}/?shop=${storeId}`);
   await storeHours.waitFor();
   const overnight=page.getByText('من 22:00 إلى 02:00 من اليوم التالي',{exact:true});
   assert.equal(await overnight.count(),0);
   await storeHours.click();
   await page.getByText('بتوقيت عدن · تُعرض كل فترة ضمن يوم بدايتها.',{exact:true}).waitFor();
   const sunday=page.getByText('الأحد',{exact:true}).locator('..');
   await sunday.getByText('من 09:00 إلى 12:00',{exact:true}).waitFor();
   await sunday.getByText('من 22:00 إلى 02:00 من اليوم التالي',{exact:true}).waitFor();
   const periods=await sunday.innerText();
   assert.ok(periods.indexOf('09:00')<periods.indexOf('22:00'));
   await page.getByText('السبت',{exact:true}).locator('..').getByText('طوال اليوم',{exact:true}).waitFor();
   assert.equal(await page.getByText('الاثنين',{exact:true}).count(),0);
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   if(process.env.BTHWANI_BROWSER_COVERAGE_DIR){
    await storeHours.scrollIntoViewIfNeeded();
    await page.screenshot({path:path.join(process.env.BTHWANI_BROWSER_COVERAGE_DIR,'customer-store-hours.png')});
   }
   await storeHours.press('Space');
   assert.equal(await storeHours.getAttribute('aria-expanded'),'false');
   assert.equal(await overnight.count(),0);
   const disabledSchedule=await saveAvailability({scheduleEnabled:false,weeklyHours:allDayHours});
   assert.equal(disabledSchedule.status,200,'PUT disabled schedule status '+disabledSchedule.status);
   latestAvail=await disabledSchedule.json();
   assert.equal(latestAvail.scheduleEnabled,false);
   assert.deepEqual(latestAvail.weeklyHours,allDayHours);
   stage='verify paused store discovery and checkout guard';
   const pauseRes=await saveAvailability({acceptingOrders:false,pauseReason:'استراحة الغداء'});
   assert.equal(pauseRes.status,200,'PUT pause status '+pauseRes.status);
   latestAvail=await pauseRes.json();
   try{
    await navigate(url);
    await page.getByText('مغلق مؤقتًا',{exact:true}).waitFor();
    await page.getByText('استراحة الغداء',{exact:true}).waitFor();
    await page.getByText('استلام من المتجر',{exact:true}).first().waitFor();
    assert.equal(await page.getByText('توصيل',{exact:true}).count(),0);
    await page.getByText('تصفّح المتجر',{exact:true}).first().click();
    await page.getByText('المتجر لا يستقبل طلبات جديدة حاليًا',{exact:true}).first().waitFor();
    assert.equal(await storeHours.count(),0);
    await page.getByText('استراحة الغداء',{exact:true}).waitFor();
    await page.getByText('استلام من المتجر',{exact:true}).first().waitFor();
    assert.equal(await page.getByText('توصيل',{exact:true}).count(),0);
    await add(free).click();
    await page.getByText('المتجر لا يستقبل طلبات جديدة حاليًا.',{exact:true}).waitFor();
    assert.ok(await confirm.isDisabled());
    stage='reopen store before testing delivery-only eligibility';
    const reopened=await saveAvailability({acceptingOrders:true,pauseReason:''});
    assert.equal(reopened.status,200,'PUT reopen orders status '+reopened.status);
    latestAvail=await reopened.json();
    assert.equal(latestAvail.scheduleEnabled,false);
    assert.deepEqual(latestAvail.weeklyHours,allDayHours);
    stage='delivery-only store without coverage blocks both free and mixed carts';
    const deliveryOnly=await saveAvailability({pickupEnabled:false,deliveryEnabled:true});
    assert.equal(deliveryOnly.status,200);
    latestAvail=await deliveryOnly.json();
    await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
    await scheduleSearch.fill(String(storeId));
    await offersPickup.click();
    await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
    const offersDelivery=page.getByRole('button',{name:'يدعم التوصيل',exact:true});
    await offersDelivery.click();
    assert.equal(await offersPickup.getAttribute('aria-pressed'),'false');
    await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
    await offersDelivery.click();
    await page.getByText('لا توجد مناطق توصيل متاحة حاليًا.',{exact:true}).waitFor();
    await acceptsNow.click();
    await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
    await acceptsNow.click();
    await page.getByRole('button',{name:'تصفّح المتجر',exact:true}).click();
    await confirm.waitFor();
    assert.equal(await free.getByRole('textbox',{name:/^كمية /}).inputValue(),'1');
    await page.getByText('الطلب المجاني يتطلب الاستلام من المتجر، وهو غير متاح حاليًا.',{exact:true}).waitFor();
    assert.ok(await confirm.isDisabled());
    await add(paid).click();
    await page.getByText('الإجمالي 150 YER',{exact:true}).waitFor();
    const blocked=page.getByText('لا يمكن تأكيد الطلب الآن. لا توجد منطقة توصيل متاحة والاستلام من المتجر متوقف.',{exact:true});
    await blocked.waitFor();
    assert.ok(await confirm.isDisabled());
    await blocked.scrollIntoViewIfNeeded();
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
    if(process.env.BTHWANI_BROWSER_COVERAGE_DIR)
     await page.screenshot({path:path.join(process.env.BTHWANI_BROWSER_COVERAGE_DIR,'customer-handover-blocked.png')});
   }finally{
    const reopenRes=await fetch(url+'/stores/'+storeId+'/availability',{method:'PUT',headers:authHeaders,body:JSON.stringify({acceptingOrders:true,pauseReason:'',pickupEnabled:currentAvail.pickupEnabled,deliveryEnabled:currentAvail.deliveryEnabled,revision:latestAvail.revision})});
    assert.equal(reopenRes.status,200,'PUT reopen status '+reopenRes.status);
   }
   console.log('PASS actual Customer buys three fixed 250 g packs at exact price and releases all three on cancellation');
  }
 }catch(e){throw new Error(stage+': '+e.message.split('\n')[0],{cause:e});}
 finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error('Customer price browser',e.name,e.message.split('\n')[0]);process.exitCode=1});
