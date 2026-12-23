const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const {randomUUID}=require('node:crypto');
const assert=require('node:assert/strict');

async function verify(){
 const [url,[email,password],storeId,paidId,freeId,packId,merchantToken,secondCart]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const root=path.resolve(process.env.BTHWANI_WORKTREE,'apps','customer','dist');
 // Match the exact resource rather than a serialized query. New optional
 // projections must not silently disable the outage/retry assertions below.
 const storeProfile=id=>u=>u.origin===url&&u.pathname===`/public/stores/${id}`;
 let stage='launch';
 const coverage=new BrowserCoverage();
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await page.route(url+'/**',route=>{
   const pathname=new URL(route.request().url()).pathname;
   if(pathname==='/'||/^\/store\/[0-9]+$/.test(pathname))return route.fulfill({path:path.join(root,'index.html')});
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
  await page.route(`${url}/public/stores?*`,route=>route.abort(),{times:1});
  await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
  await page.getByText('تعذّر عرض المتاجر.',{exact:true}).waitFor();
  await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).press('Enter');
  await page.getByLabel('البحث في المتاجر').waitFor();
  const customerTab=(name)=>page.getByRole('button',{name,exact:true}).click();
  stage='open direct store';
  await navigate(url+'/store/'+storeId);
  await customerTab('حسابي');
  const signIn=async ([name,secret])=>{
   await page.getByLabel('البريد الإلكتروني').fill(name);
   await page.getByLabel('كلمة المرور').fill(secret);
   await page.getByText('دخول',{exact:true}).click();
   await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
  };
  stage='sign in';
  await signIn([email,password]);
  await navigate(url+'/store/'+storeId);
  const free=page.getByTestId('market-offer-'+freeId);
  const paid=page.getByTestId('market-offer-'+paidId);
  const yer=minor=>(minor/100).toFixed(2);
  const expectOffer=async(row,price,unit,stock)=>{
   await row.getByText(`${yer(price)} YER`,{exact:true}).waitFor();
   await row.getByText(unit,{exact:true}).waitFor();
   await row.getByText(`المتاح ${stock}`,{exact:true}).waitFor();
  };
  stage='verify zero and paid offers';
  await expectOffer(free,0,'piece',5);
  await expectOffer(paid,150,'piece',5);
  const add=(row)=>row.getByRole('button',{name:/^إضافة /});
  const confirm=page.getByRole('button',{name:'تأكيد الطلب',exact:true});
  stage='select free offer';
  await add(free).click();
  await page.getByText('الإجمالي 0.00 YER',{exact:true}).waitFor();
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
  await customerTab('طلباتي');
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
  await expectOffer(free,0,'piece',5);
  await add(free).click();
  stage='select mixed offers';
  await add(paid).click();
  await page.getByText('الإجمالي 1.50 YER',{exact:true}).waitFor();
  assert.ok(await confirm.isEnabled());
  const linePrice=(id,price,total)=>page.getByTestId('cart-line-'+id).getByText(
   `سعر الوحدة \u2066${yer(price)} YER\u2069 · المجموع \u2066${yer(total)} YER\u2069`,{exact:true});
  await linePrice(freeId,0,0).waitFor();
  await linePrice(paidId,150,150).waitFor();
  stage='compare reviewed basket with an editable budget';
  await page.getByRole('button',{name:'مقارنة السلة بميزانيتي',exact:true}).click();
  const budget=page.getByLabel('ميزانية الأصناف',{exact:true});
  const compare=page.getByRole('button',{name:'مقارنة الأسعار الحالية',exact:true});
  assert.ok(await compare.isDisabled());
  await budget.fill('١٫٠٠');
  await page.getByRole('button',{name:'إخفاء السلة',exact:true}).click();
  assert.equal(await budget.isVisible(),false);
  await page.getByRole('button',{name:'مراجعة السلة',exact:true}).click();
  assert.equal(await budget.inputValue(),'١٫٠٠');
  await page.getByRole('button',{name:'استخدام إجمالي السلة كميزانية',exact:true}).click();
  assert.equal(await budget.inputValue(),'1.50');
  await budget.fill('١٫٠٠');
  const budgetPath=url+'/public/stores/'+storeId+'/basket-budget-preview';
  await page.route(budgetPath,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
  await compare.click();
  await page.getByText('تعذرت المقارنة. أعد المحاولة.',{exact:true}).waitFor();
  const previewResponse=page.waitForResponse(r=>r.url()===budgetPath&&r.request().method()==='POST');
  await compare.click();
  const preview=await previewResponse;
  assert.equal(preview.status(),200);
  assert.equal((await preview.json()).remainingMinor,-50);
  await page.getByText('تتجاوز السلة الميزانية بمقدار 0.50 YER',{exact:true}).waitFor();
  await budget.fill('2');
  assert.equal(await page.getByText(/تتجاوز السلة الميزانية بمقدار/).count(),0);
  await compare.click();
  await page.getByText('المتبقي من الميزانية 0.50 YER',{exact:true}).waitFor();
  await page.getByRole('button',{name:'مقارنة السلة بميزانيتي',exact:true}).click();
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
  await customerTab('طلباتي');
  const mixedCard=page.getByText('طلب رقم '+order.id,{exact:true}).locator('..');
  await mixedCard.getByText('غير مدفوع',{exact:true}).waitFor();
  await mixedCard.getByText('بانتظار قبول المتجر',{exact:true}).waitFor();
  await mixedCard.getByText(/الإجمالي\s*\u20661\.50 YER\u2069/).waitFor();
  await mixedCard.getByText('الدفع بالمحفظة',{exact:true}).waitFor();
  console.log('PASS actual Customer free pickup cancellation and mixed checkout');
  if(packId!==undefined&&packId!==null){
   stage='buy exact fixed measurement packs';
   await navigate(url+'/?shop='+storeId);
   const pack=page.getByTestId('market-offer-'+packId);
   await expectOffer(pack,300,'عبوة 250 غ',8);
   stage='verify fixed-pack quantity input';
   const quantity=pack.getByLabel('كمية Synthetic fixed mass pack',{exact:true});
   const packWrites=[];
   page.on('request',r=>{if(r.url()===url+'/orders'&&r.method()==='POST')packWrites.push(r)});
   for(const invalid of ['','1.5','1e2','9','10001']){
    await quantity.fill(invalid);
    assert.equal(await quantity.inputValue(),invalid);
    assert.equal(await page.getByTestId('cart-line-'+packId).getByText(/سعر الوحدة/).count(),0);
    assert.ok(await confirm.isDisabled());
    const summary=page.getByTestId('store-cart-summary-bar');
    await summary.getByText('تحتاج السلة إلى مراجعة',{exact:true}).waitFor();
    assert.equal(await summary.getByText(/YER/).count(),0);
   }
   await quantity.fill('٣');
   await page.getByText('الإجمالي 9.00 YER',{exact:true}).waitFor();
  await page.getByTestId('store-cart-summary-bar').getByText('أصناف السلة: 1',{exact:true}).waitFor();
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
   await page.getByText('الإجمالي 0.74 YER',{exact:true}).waitFor();
   await navigate(url);
   const baskets=page.getByTestId('basket-review');
   const basketButtons=baskets.getByRole('button',{name:'فتح سلة المتجر',exact:true});
   await customerTab('السلة');
   await baskets.waitFor();
   assert.equal(await basketButtons.count(),2);
   await customerTab('الرئيسية');
   await page.getByLabel('البحث في المتاجر').fill('مستحيل مطابقته في اختبار السلة');
   await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
   await customerTab('السلة');
   await baskets.waitFor();
   assert.equal(await basketButtons.count(),2);
   stage='review Store baskets independently before initiating checkout';
   const secondRead=storeProfile(secondStoreId);
   const failedRead=page.waitForResponse(r=>secondRead(new URL(r.url()))&&r.request().method()==='GET'&&r.status()===503);
   await page.route(secondRead,route=>route.fulfill({status:503,json:{code:'unavailable'}}),{times:1});
   const reviewWrites=[];
   page.on('request',r=>{
    if(new URL(r.url()).pathname.startsWith('/orders')&&r.method()!=='GET')reviewWrites.push(r);
   });
   const openReview=()=>page.getByRole('button',{name:'مراجعة سلال المتاجر',exact:true}).click();
   const primaryReview=page.getByTestId(`basket-review-${storeId}`);
   const secondReview=page.getByTestId(`basket-review-${secondStoreId}`);
   await openReview();
   await failedRead;
   await primaryReview.getByText('مجموع أصناف المتجر: 9.00 YER',{exact:true}).waitFor();
   await secondReview.getByText('تعذّر التحقق من هذا المتجر. لم تتغير سلته.',{exact:true}).waitFor();
   await secondReview.getByRole('button',{name:'إعادة التحقق',exact:true}).click();
   await secondReview.getByText('مجموع أصناف المتجر: 0.74 YER',{exact:true}).waitFor();
   assert.equal(reviewWrites.length,0);
   await primaryReview.getByRole('button',{name:'فتح سلة المتجر',exact:true}).click();
   await page.getByText('الإجمالي 9.00 YER',{exact:true}).waitFor();
   assert.equal(await quantity.inputValue(),'٣');
   assert.equal(await secondLine.count(),0);
   assert.equal(packWrites.length,0);
   stage='preserve private draft across temporary account read';
   const profileURL=url+'/me';
   const failProfile=route=>route.fulfill({status:503,contentType:'application/json',body:'{}'});
   await page.route(profileURL,failProfile);
   try{
    // A failed identity read removes the authorized projection until recovery.
    await page.getByText('الإجمالي 9.00 YER',{exact:true}).waitFor({state:'detached'});
    assert.ok(await quantity.isDisabled());
   }finally{await page.unroute(profileURL,failProfile)}
   await page.getByText('الإجمالي 9.00 YER',{exact:true}).waitFor();
   assert.equal(await quantity.inputValue(),'٣');
   assert.ok(await confirm.isEnabled());
   stage='preserve fixed-pack draft while browsing marketplace';
   await page.getByRole('button',{name:'العودة إلى مراجعة السلال',exact:true}).click();
   await page.getByRole('button',{name:'العودة إلى المتاجر',exact:true}).click();
   // The deliberately excluding search above remains active across Store navigation.
   await page.getByLabel('البحث في المتاجر').fill('');
   const savedCart=page.getByTestId(`market-store-${storeId}`);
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
   await customerTab('السلة');
   await openReview();
   await primaryReview.getByText('راجع الأسعار أو الكميات في سلة هذا المتجر.',{exact:true}).waitFor();
   assert.equal(await primaryReview.getByText('مجموع أصناف المتجر:',{exact:false}).count(),0);
   await secondReview.getByText('مجموع أصناف المتجر: 0.74 YER',{exact:true}).waitFor();
   assert.equal(reviewWrites.length,0);
   console.log('PASS independent Store basket review checks current offers, isolates failed reads and changed prices, and writes nothing');
   await primaryReview.getByRole('button',{name:'فتح سلة المتجر',exact:true}).click();
   await expectOffer(pack,325,'عبوة 250 غ',8);
   await pack.getByText('تغير العرض.',{exact:false}).waitFor();
   assert.equal(await quantity.inputValue(),'٣');
   assert.ok(await confirm.isDisabled());
   assert.equal(packWrites.length,0);
   await pack.getByRole('button',{name:'اعتماد العرض الحالي — Synthetic fixed mass pack',exact:true}).click();
   await page.getByText('الإجمالي 9.75 YER',{exact:true}).waitFor();
   stage='review fixed-pack after price restoration';
   // Return the synthetic fixture to its original price and require review again.
   await page.getByRole('button',{name:'العودة إلى مراجعة السلال',exact:true}).click();
   await page.getByRole('button',{name:'العودة إلى المتاجر',exact:true}).click();
   await savedCart.waitFor();
   const restored=await merchantContext.request.put(itemsURL+'/'+packId,{headers,data:{title,unit,priceMinor,currency,stockQty,available,revision:updated.revision}});
   assert.equal(restored.status(),200);
   await merchantContext.close();
   await savedCart.getByRole('button',{name:'تصفّح المتجر',exact:true}).click();
   await expectOffer(pack,300,'عبوة 250 غ',8);
   assert.ok(await confirm.isDisabled());
   await pack.getByRole('button',{name:'اعتماد العرض الحالي — Synthetic fixed mass pack',exact:true}).click();
   await page.getByText('الإجمالي 9.00 YER',{exact:true}).waitFor();
   assert.equal(packWrites.length,0);
   stage='edit the cart while checkout attempts are unavailable';
   const attemptsRead=u=>u.pathname==='/orders/checkout-attempts';
   await page.route(attemptsRead,route=>route.fulfill({status:503,json:{code:'unavailable'}}));
   await navigate(url+'/store/'+storeId);
   await page.getByText('تعذرت قراءة محاولات الشراء. أعد تحديث الحساب قبل متابعة الحجز.',{exact:true}).waitFor();
   await expectOffer(pack,300,'عبوة 250 غ',8);
   assert.ok(await confirm.isDisabled());
   await quantity.fill('٤');
   await page.getByText('الإجمالي 12.00 YER',{exact:true}).waitFor();
   await quantity.fill('٣');
   await page.getByText('الإجمالي 9.00 YER',{exact:true}).waitFor();
   assert.equal(packWrites.length,0);
   await page.unroute(attemptsRead);
   await page.getByRole('button',{name:'إعادة قراءة محاولات الشراء',exact:true}).click();
   await expectOffer(pack,300,'عبوة 250 غ',8);
   await confirm.click({trial:true});
   assert.equal(await quantity.inputValue(),'٣');
   stage='verify rebuilt cart responsive controls and live theme';
   const {themes}=await import('../../../packages/design-tokens/src/index.ts');
   const rgb=hex=>'rgb('+hex.slice(1).match(/../g).map(x=>Number.parseInt(x,16)).join(', ')+')';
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
   stage='commit exactly one Store from the basket review';
   await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
   await customerTab('السلة');
   await openReview();
   await primaryReview.getByText('مجموع أصناف المتجر: 9.00 YER',{exact:true}).waitFor();
   await secondReview.getByText('مجموع أصناف المتجر: 0.74 YER',{exact:true}).waitFor();
   await primaryReview.getByRole('button',{name:'فتح سلة المتجر',exact:true}).click();
   const siblingOutage=route=>route.fulfill({status:503,json:{code:'unavailable'}});
   await page.route(secondRead,siblingOutage);
   const response=page.waitForResponse(r=>r.url()===url+'/orders'&&r.request().method()==='POST');
   await confirm.click();
   const result=await response;assert.equal(result.status(),200);
   const order=await result.json();
   assert.deepEqual(order.items,[{itemId:packId,title:'Synthetic fixed mass pack',unit:'عبوة 250 غ',unitPriceMinor:300,quantity:3,lineTotalMinor:900}]);
   assert.equal(order.totalMinor,900);assert.equal(order.paymentStatus,'unpaid');
   await page.getByTestId(`basket-review-order-${order.id}`).waitFor();
   await secondReview.getByText('تعذّر التحقق من هذا المتجر. لم تتغير سلته.',{exact:true}).waitFor();
   await page.unroute(secondRead,siblingOutage);
   await secondReview.getByRole('button',{name:'إعادة التحقق',exact:true}).click();
   await secondReview.getByText('مجموع أصناف المتجر: 0.74 YER',{exact:true}).waitFor();
   assert.equal(await primaryReview.count(),0);
   assert.equal(packWrites.length,1);
   console.log('PASS independent review reports the confirmed Store order and recovers the other unsubmitted basket without a second write');
   await page.getByTestId(`basket-review-order-${order.id}`)
    .getByRole('button',{name:'عرض إيصال الطلب',exact:true}).click();
   await page.getByTestId('customer-order-receipt').getByText('طلب رقم '+order.id,{exact:true}).waitFor();
   assert.equal(packWrites.length,1);
   await page.getByRole('button',{name:'العودة إلى السلال',exact:true}).click();
   await page.getByText('سلتي',{exact:true}).waitFor();
   console.log('PASS reviewed Store order opens its authorized receipt without another checkout');
   await customerTab('طلباتي');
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
   let recoveryErrors=0;
   page.on('pageerror',()=>{recoveryErrors++});
   stage='recover the committed Store while an independent Store remains pending after restart';
   const secondStoreOffers=await (await page.request.get(url+'/public/stores/'+secondStoreId+'/items')).json();
   const secondOffer=secondStoreOffers.find(item=>item.id===secondItemId);
   const pendingReview={storeId:secondStoreId,requestId:randomUUID(),handoverMethod:'pickup',items:[{itemId:secondItemId,quantity:2,
    expected:{title:secondOffer.title,unit:secondOffer.unit,priceMinor:secondOffer.priceMinor,currency:secondOffer.currency}}]};
   const firstReview={...result.request().postDataJSON(),requestId:randomUUID()};
   // An older attempt must not erase a different cart created since that review.
   await navigate(url+'/store/'+storeId);
   await add(page.getByTestId('market-offer-'+freeId)).click();
   await page.getByText('الإجمالي 0.00 YER',{exact:true}).waitFor();
   const browserWrites={Origin:url};
   const attemptsURL=url+'/orders/checkout-attempts';
   const groupId=randomUUID();
   const groupURL=url+'/orders/checkout-journey?journeyId='+groupId;
   for(const data of [firstReview,pendingReview]){
    const prepared=await page.request.put(groupURL,{headers:browserWrites,data});
    assert.equal(prepared.status(),200);
   }
   const lost=await page.request.post(url+'/orders',{headers:browserWrites,data:firstReview});
   assert.equal(lost.status(),200);
   const committedAfterLoss=await lost.json();
   const getAttempts=async()=>{
    const current=await page.request.get(attemptsURL);
    assert.equal(current.status(),200);
    return (await current.json()).map(attempt=>attempt.requestId).sort();
   };
   assert.deepEqual(await getAttempts(),[firstReview.requestId,pendingReview.requestId].sort());
   const writesBeforeRecovery=packWrites.length;
   await navigate(url+'/?cart=1');
   await page.getByText('سلتي',{exact:true}).waitFor();
   await page.getByRole('button',{name:'المحاولات المحفوظة (2)',exact:true}).click();
   await page.getByText('محاولة شراء محفوظة',{exact:true}).waitFor();
   await customerTab('المفضلة');
   await page.getByRole('button',{name:'المتاجر المفضلة',exact:true}).waitFor();
   await customerTab('المتاجر');
   const storeSearch=page.getByLabel('البحث في المتاجر',{exact:true});
   await storeSearch.waitFor();
   await customerTab('مناطق التوصيل');
   await page.getByText('تصفية حسب الخدمة',{exact:true}).waitFor();
   await storeSearch.fill('synthetic-search');
   await customerTab('يدعم الاستلام');
   await customerTab('تصفية');
   await page.getByText('تصفية حسب الخدمة',{exact:true}).waitFor({state:'hidden'});
   await customerTab('مناطق التوصيل');
   await page.getByText('تصفية حسب الخدمة',{exact:true}).waitFor();
   assert.equal(await storeSearch.inputValue(),'synthetic-search');
   assert.equal(await page.getByRole('button',{name:'يدعم الاستلام',exact:true}).getAttribute('aria-pressed'),'true');
   assert.equal(await page.getByText('محاولة شراء محفوظة',{exact:true}).count(),0);
   assert.deepEqual(await getAttempts(),[firstReview.requestId,pendingReview.requestId].sort());
   assert.equal(packWrites.length,writesBeforeRecovery);
   await navigate(url+'/?shop='+storeId);
   await page.getByText('محاولة شراء محفوظة',{exact:true}).waitFor();
   await page.getByRole('button',{name:'محاولة المتجر رقم '+secondStoreId,exact:true}).waitFor();
   await page.getByRole('button',{name:'إنهاء المحاولة السابقة',exact:true}).click();
   await page.getByRole('button',{name:'محاولة المتجر رقم '+secondStoreId,exact:true}).click();
   await page.getByRole('button',{name:'إنهاء المحاولة السابقة',exact:true}).waitFor();
   assert.equal(await page.getByRole('button',{name:'تأكيد إنهاء المحاولة',exact:true}).count(),0);
   await page.getByRole('button',{name:'محاولة المتجر رقم '+storeId,exact:true}).click();
   await page.getByRole('button',{name:'إنهاء المحاولة السابقة',exact:true}).click();
   await page.route(url+'/orders/checkout-attempt/'+firstReview.requestId+'/close',async route=>{
    assert.equal((await route.fetch()).status(),200);
    await route.abort();
   },{times:1});
   await page.getByRole('button',{name:'تأكيد إنهاء المحاولة',exact:true}).click();
   await page.getByText('تم تسجيل الطلب رقم '+committedAfterLoss.id,{exact:false}).waitFor();
   assert.deepEqual(await getAttempts(),[pendingReview.requestId]);
   assert.equal(packWrites.length,writesBeforeRecovery);
   await navigate(url+'/store/'+storeId);
   await page.getByText('الإجمالي 0.00 YER',{exact:true}).waitFor();
   await page.getByRole('button',{name:'إفراغ سلة هذا المتجر',exact:true}).click();
   await page.getByRole('button',{name:'تأكيد إفراغ السلة',exact:true}).click();
   console.log('PASS recovering an older checkout preserves the independently edited Customer cart');
   const outageReview={...firstReview,requestId:randomUUID()};
   const outageAttempt=await page.request.put(url+'/orders/checkout-attempt',{headers:browserWrites,data:outageReview});
   assert.equal(outageAttempt.status(),200);
   await navigate(url+'/?shop='+storeId);
   await page.getByText('محاولة شراء محفوظة',{exact:true}).waitFor();
   await page.route(url+'/orders/requests/'+outageReview.requestId,route=>route.fulfill({status:503,json:{code:'unavailable'}}));
   await page.getByRole('button',{name:'إنهاء المحاولة السابقة',exact:true}).click();
   await page.getByRole('button',{name:'تأكيد إنهاء المحاولة',exact:true}).click();
   await page.getByText('أُنهِيت المحاولة، وتعذّر التحقق من الطلب. راجع طلباتك قبل شراء السلة مجددًا.',{exact:true}).waitFor();
   assert.deepEqual(await getAttempts(),[pendingReview.requestId]);
   assert.equal(packWrites.length,writesBeforeRecovery);
   console.log('PASS failed receipt read after closure warns without submitting another order');
   const group=(await (await page.request.get(url+'/orders/checkout-journey')).json());
   assert.equal(group.journeyId,groupId);
   const historyResponse=await page.request.get(url+'/orders/checkout-journeys?limit=20');
   assert.equal(historyResponse.status(),200);
   const history=await historyResponse.json();
   assert.ok(history.length<=20);
   assert.deepEqual(history.find(journey=>journey.journeyId===groupId)?.stores,group.stores);
   assert.deepEqual(group.stores.find(x=>x.storeId===storeId),
    {requestId:firstReview.requestId,storeId,state:'recorded',orderId:committedAfterLoss.id});
   assert.deepEqual(group.stores.find(x=>x.storeId===secondStoreId),
    {requestId:pendingReview.requestId,storeId:secondStoreId,state:'pending',orderId:null});
   await customerTab('السلة');
   await page.getByRole('button',{name:'استعادة نتائج مراجعة السلال',exact:true}).click();
   await page.getByTestId(`basket-review-order-${committedAfterLoss.id}`).waitFor();
   const storedSibling=page.getByTestId('checkout-journey-'+pendingReview.requestId);
   await storedSibling.getByText('محاولة محفوظة بانتظار المتابعة',{exact:false}).waitFor();
   await storedSibling.getByRole('button',{name:'عرض المحاولة المحفوظة',exact:true}).click();
   await page.getByText('المتجر رقم '+secondStoreId+'. سنستعلم عن النتيجة قبل إعادة الحجز.',{exact:true}).waitFor();
   await customerTab('السلة');
   await page.getByRole('button',{name:'استعادة نتائج مراجعة السلال',exact:true}).click();
   await page.getByTestId(`basket-review-order-${committedAfterLoss.id}`).waitFor();


   const siblingReceipt=await page.request.get(url+'/orders/requests/'+pendingReview.requestId);
   assert.equal(siblingReceipt.status(),404);
   const afterStock=await (await page.request.get(url+'/public/stores/'+secondStoreId+'/items')).json();
   assert.equal(afterStock.find(item=>item.id===secondItemId).stockQty,secondOffer.stockQty);
   const closedSibling=await page.request.post(url+'/orders/checkout-attempt/'+pendingReview.requestId+'/close',{headers:browserWrites});
   assert.equal(closedSibling.status(),200);
   await customerTab('طلباتي');
   const recoveredCard=page.getByText('طلب رقم '+committedAfterLoss.id,{exact:true}).locator('..');
   await recoveredCard.getByText('إلغاء الطلب',{exact:true}).click();
   await recoveredCard.getByText('تأكيد الإلغاء',{exact:true}).click();
   await recoveredCard.getByText('ملغى',{exact:true}).waitFor();
   console.log('PASS actual Customer reload recovers one lost reply without reordering while another Store remains untouched');
   stage='open the original multi-Store review from the second history page';
   // Move the recovered review just beyond the first page without placing orders.
   for(let n=0;n<20;n++){
    const data={...pendingReview,requestId:randomUUID()};
    const saved=await page.request.put(url+'/orders/checkout-journey?journeyId='+randomUUID(),{headers:browserWrites,data});
    assert.equal(saved.status(),200);
    const closed=await page.request.post(url+'/orders/checkout-attempt/'+data.requestId+'/close',{headers:browserWrites});
    assert.equal(closed.status(),200);
   }
   await navigate(url+'/?cart=1');
   await page.getByRole('button',{name:'عرض السجل',exact:true}).click();
   const showMore=page.getByRole('button',{name:'عرض المزيد من السجل',exact:true});
   for(let n=0;n<3;n++)await showMore.click();
   const more=page.getByRole('button',{name:'تحميل مراجعات أقدم',exact:true});
   await more.waitFor();
   assert.equal(await page.getByTestId(/^journey-history-/).count(),19);
   await more.click();
   await page.getByText('تم تحميل مراجعات أقدم.',{exact:true}).waitFor();
   await page.getByTestId('journey-history-'+groupId).getByRole('button',{name:'عرض المراجعة'}).click();
   await page.getByTestId('checkout-journey-'+firstReview.requestId).getByText(/طلب مسجّل/).waitFor();
   await storedSibling.getByText(/أُنهيت المحاولة دون طلب/).waitFor();
   await page.getByTestId(`basket-review-order-${committedAfterLoss.id}`).waitFor();
   assert.equal(packWrites.length,writesBeforeRecovery);
   assert.deepEqual(await getAttempts(),[]);
   assert.equal(recoveryErrors,0);
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   console.log('PASS historical review restores its own recorded and closed Stores without another order');
   stage='continue a pending sibling from a resumed multi-Store review';
   const resumedGroupId=randomUUID();
   const resumedFirst={...firstReview,requestId:randomUUID()};
   // The saved review differs from the current editable two-item cart.
   const resumedSecond={...pendingReview,requestId:randomUUID(),
    items:pendingReview.items.map(item=>({...item,quantity:1}))};
   const resumedGroupURL=url+'/orders/checkout-journey?journeyId='+resumedGroupId;
   for(const data of [resumedFirst,resumedSecond]){
    const prepared=await page.request.put(resumedGroupURL,{headers:browserWrites,data});
    assert.equal(prepared.status(),200);
   }
   const firstCommitted=await page.request.post(url+'/orders',{headers:browserWrites,data:resumedFirst});
   assert.equal(firstCommitted.status(),200);
   const resumedOrder=await firstCommitted.json();
   // The first Store was committed before restart. Acknowledge its saved
   // attempt so later independent browser scenarios do not open its recovery.
   const firstClosed=await page.request.post(url+'/orders/checkout-attempt/'+resumedFirst.requestId+'/close',{headers:browserWrites});
   assert.equal(firstClosed.status(),200);
   const stockAtResume=await (await page.request.get(url+'/public/stores/'+secondStoreId+'/items')).json();
   const secondStock=stockAtResume.find(item=>item.id===secondItemId).stockQty;
   await navigate(url+'/?cart=1');
   await page.getByRole('button',{name:'استعادة نتائج مراجعة السلال',exact:true}).click();
   await page.getByTestId('basket-review-order-'+resumedOrder.id).waitFor();
   const pendingSibling=page.getByTestId('checkout-journey-'+resumedSecond.requestId);
   await pendingSibling.getByRole('button',{name:'عرض المحاولة المحفوظة',exact:true}).click();
   await page.getByText('المتجر رقم '+secondStoreId+'. سنستعلم عن النتيجة قبل إعادة الحجز.',{exact:true}).waitFor();
   const writesBeforeSibling=packWrites.length;
   const receiptReads=[];
   const collectReceipt=r=>{if(r.url()===url+'/orders/requests/'+resumedSecond.requestId)receiptReads.push(r)};
   page.on('request',collectReceipt);
   const siblingResponse=page.waitForResponse(r=>r.url()===url+'/orders'&&r.request().method()==='POST');
   await page.getByRole('button',{name:'متابعة الحجز السابق',exact:true}).click();
   const siblingResult=await siblingResponse;
   assert.equal(siblingResult.status(),200);
   const siblingOrder=await siblingResult.json();
   assert.equal(siblingResult.request().postDataJSON().requestId,resumedSecond.requestId);
   assert.equal(siblingOrder.storeId,secondStoreId);
   await page.getByTestId('basket-review-order-'+siblingOrder.id).waitFor();
   await page.getByTestId('basket-review-order-'+resumedOrder.id).waitFor();
   page.off('request',collectReceipt);
   assert.equal(receiptReads.length,1);
   assert.equal(packWrites.length,writesBeforeSibling+1);
   const stockAfterSibling=await (await page.request.get(url+'/public/stores/'+secondStoreId+'/items')).json();
   assert.equal(stockAfterSibling.find(item=>item.id===secondItemId).stockQty,secondStock-1);
   const resumedRead=await (await page.request.get(resumedGroupURL)).json();
   assert.deepEqual(resumedRead.stores.find(item=>item.requestId===resumedSecond.requestId),{
    requestId:resumedSecond.requestId,storeId:secondStoreId,state:'recorded',orderId:siblingOrder.id
   });
   for(const recorded of [resumedOrder,siblingOrder]){
    const cancelled=await page.request.post(url+'/orders/'+recorded.id+'/cancel',{
     headers:browserWrites,data:{revision:recorded.revision}
    });
    assert.equal(cancelled.status(),200);
    assert.equal((await cancelled.json()).status,'cancelled');
   }
   const restoredSibling=await (await page.request.get(url+'/public/stores/'+secondStoreId+'/items')).json();
   assert.equal(restoredSibling.find(item=>item.id===secondItemId).stockQty,secondStock);
   console.log('PASS resumed sibling reconciles and records exactly one order in the original review');
   stage='reject changed terms for a pending sibling without disturbing the recorded Store';
   const changedGroupId=randomUUID();
   const changedFirst={...firstReview,requestId:randomUUID()};
   const changedSibling={...pendingReview,requestId:randomUUID()};
   const changedGroupURL=url+'/orders/checkout-journey?journeyId='+changedGroupId;
   for(const data of [changedFirst,changedSibling]){
    const saved=await page.request.put(changedGroupURL,{headers:browserWrites,data});
    assert.equal(saved.status(),200);
   }
   const changedFirstResponse=await page.request.post(url+'/orders',{headers:browserWrites,data:changedFirst});
   assert.equal(changedFirstResponse.status(),200);
   const changedFirstOrder=await changedFirstResponse.json();
   const closeFirst=await page.request.post(url+'/orders/checkout-attempt/'+changedFirst.requestId+'/close',{headers:browserWrites});
   assert.equal(closeFirst.status(),200);
   const secondItemsURL=url+'/stores/'+secondStoreId+'/items';
   const secondMerchant=await browser.newContext();
   const secondOwnerItems=await secondMerchant.request.get(secondItemsURL,{headers});
   assert.equal(secondOwnerItems.status(),200);
   const beforeChange=(await secondOwnerItems.json()).find(item=>item.id===secondItemId);
   const {title:secondTitle,unit:secondUnit,priceMinor:secondPrice,currency:secondCurrency,
    stockQty:secondQty,available:secondAvailable,revision:secondRevision}=beforeChange;
   const changeSecond=await secondMerchant.request.put(secondItemsURL+'/'+secondItemId,{headers,data:{
    title:secondTitle,unit:secondUnit,priceMinor:secondPrice+1,currency:secondCurrency,
    stockQty:secondQty,available:secondAvailable,revision:secondRevision
   }});
   assert.equal(changeSecond.status(),200);
   const changedItem=await changeSecond.json();
   try{
    await navigate(url+'/?cart=1');
    await page.getByRole('button',{name:'استعادة نتائج مراجعة السلال',exact:true}).click();
    await page.getByTestId('basket-review-order-'+changedFirstOrder.id).waitFor();
    const changedPending=page.getByTestId('checkout-journey-'+changedSibling.requestId);
    await changedPending.getByRole('button',{name:'عرض المحاولة المحفوظة',exact:true}).click();
    const writesBeforeChanged=packWrites.length;
    const rejected=page.waitForResponse(r=>r.url()===url+'/orders'&&r.request().method()==='POST');
    await page.getByRole('button',{name:'متابعة الحجز السابق',exact:true}).click();
    const rejectedResponse=await rejected;
    assert.equal(rejectedResponse.status(),409);
    assert.equal(rejectedResponse.request().postDataJSON().requestId,changedSibling.requestId);
    await page.getByText('لا يمكن متابعة الحجز بهذه المراجعة. يمكنك إنهاء المحاولة ثم مراجعة طلب جديد.',{exact:true}).waitFor();
    assert.equal(packWrites.length,writesBeforeChanged+1);
    assert.equal((await page.request.get(url+'/orders/requests/'+changedSibling.requestId)).status(),404);
    const afterRejection=await (await page.request.get(url+'/public/stores/'+secondStoreId+'/items')).json();
    assert.equal(afterRejection.find(item=>item.id===secondItemId).stockQty,secondQty);
    await page.getByRole('button',{name:'إنهاء المحاولة السابقة',exact:true}).click();
    await page.getByRole('button',{name:'تأكيد إنهاء المحاولة',exact:true}).click();
    await page.getByText('تم إنهاء المحاولة. راجع طلباتك.',{exact:true}).waitFor();
    await customerTab('السلة');
    await page.getByRole('button',{name:'استعادة نتائج مراجعة السلال',exact:true}).click();
    await page.getByTestId('basket-review-order-'+changedFirstOrder.id).waitFor();
    await page.getByTestId('checkout-journey-'+changedSibling.requestId).getByText(/أُنهيت المحاولة دون طلب/).waitFor();
    assert.equal(packWrites.length,writesBeforeChanged+1);
    const changedRead=await (await page.request.get(changedGroupURL)).json();
    assert.deepEqual(changedRead.stores.find(item=>item.requestId===changedSibling.requestId),{
     requestId:changedSibling.requestId,storeId:secondStoreId,state:'closed',orderId:null
    });
   }finally{
    const restore=await secondMerchant.request.put(secondItemsURL+'/'+secondItemId,{headers,data:{
     title:secondTitle,unit:secondUnit,priceMinor:secondPrice,currency:secondCurrency,
     stockQty:secondQty,available:secondAvailable,revision:changedItem.revision
    }});
    assert.equal(restore.status(),200);
    const cancelled=await page.request.post(url+'/orders/'+changedFirstOrder.id+'/cancel',{
     headers:browserWrites,data:{revision:changedFirstOrder.revision}
    });
    assert.equal(cancelled.status(),200);
    await secondMerchant.close();
   }
   console.log('PASS changed sibling terms require a new review while the recorded Store order remains intact');
   stage='retain other Store after purchase and isolate signed-in accounts';
   await navigate(secondURL);
   await page.getByText('الإجمالي 0.74 YER',{exact:true}).waitFor();
   assert.equal(await secondLine.inputValue(),'2');
   stage='restore owned basket independently of marketplace listing and recovery';
   const directoryURL=url+'/public/stores?includeServiceAreas=true&includeDeliverySources=true';
   const withoutSecond=async route=>{
    const result=await route.fetch();
    assert.equal(result.status(),200);
    const stores=await result.json();
    assert.ok(stores.some(store=>store.id===secondStoreId));
    await route.fulfill({response:result,json:stores.filter(store=>store.id!==secondStoreId)});
   };
   const secondShortcut=page.getByTestId(`basket-review-${secondStoreId}`).getByRole('button',{name:'فتح سلة المتجر',exact:true});
   await page.route(directoryURL,withoutSecond);
   await navigate(url);
   await page.getByLabel('البحث في المتاجر').waitFor();
   assert.equal(await page.getByTestId(`market-store-${secondStoreId}`).count(),0);
   await customerTab('السلة');
   await secondShortcut.waitFor();
   await secondShortcut.click();
   await page.getByText('الإجمالي 0.74 YER',{exact:true}).waitFor();
   assert.equal(await secondLine.inputValue(),'2');
   await page.unroute(directoryURL,withoutSecond);
   const directoryOutage=route=>route.fulfill({status:503,json:{code:'unavailable'}});
   await page.route(directoryURL,directoryOutage);
   const orderWrites=packWrites.length;
   await navigate(url);
   await page.getByText('تعذّر عرض المتاجر.',{exact:true}).waitFor();
   await page.getByRole('button',{name:'طلباتي',exact:true}).waitFor();
   await customerTab('السلة');
   await secondShortcut.waitFor();
   await secondShortcut.click();
   await page.getByText('الإجمالي 0.74 YER',{exact:true}).waitFor();
   assert.equal(packWrites.length,orderWrites);
   await page.unroute(directoryURL,directoryOutage);
   console.log('PASS owned Orders and unlisted Store basket stay reachable without the public marketplace');
   stage='discard only an unavailable Store basket on explicit confirmation';
   const temporary=route=>route.fulfill({status:503,json:{code:'unavailable'}});
   const removed=route=>route.fulfill({status:404,json:{code:'not_found'}});
   const discard=page.getByRole('button',{name:'إفراغ سلة المتجر غير المتاح',exact:true});
   await page.route(secondRead,temporary);
   await navigate(secondURL);
   await page.getByText('تعذّر عرض المتجر.',{exact:true}).waitFor();
   assert.equal(await discard.count(),0);
   await page.unroute(secondRead,temporary);
   await page.route(secondRead,removed);
   await navigate(secondURL);
   await page.getByText('هذا المتجر غير متاح حاليًا.',{exact:true}).waitFor();
   await discard.click();
   await page.getByRole('button',{name:'تراجع',exact:true}).click();
   await discard.click();
   await page.getByRole('button',{name:'تأكيد إفراغ السلة',exact:true}).click();
   await discard.waitFor({state:'hidden'});
   await page.unroute(secondRead,removed);
   await navigate(secondURL);
   await add(secondRow).waitFor();
   assert.equal(await page.getByText('الإجمالي 0.74 YER',{exact:true}).count(),0);
   assert.equal(packWrites.length,orderWrites);
   await add(secondRow).click();
   const key='bthwani.customer.cart.v1';
   const old=await page.evaluate(key=>sessionStorage.getItem(key),key);
   assert.ok(old);
   await customerTab('حسابي');
   await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).click();
   await page.getByText('دخول',{exact:true}).waitFor();
   assert.equal(await page.evaluate(key=>sessionStorage.getItem(key),key),null);
   // Simulate a still-present checkpoint from an earlier tab/account session.
   await page.evaluate(({key,old})=>sessionStorage.setItem(key,old),{key,old});
   await signIn(otherLogin);
   await navigate(secondURL);
   await add(secondRow).waitFor();
   await page.waitForFunction(key=>sessionStorage.getItem(key)===null,key);
   assert.equal(await page.getByText('الإجمالي 0.74 YER',{exact:true}).count(),0);
   await customerTab('حسابي');
   await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).click();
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
   await page.getByRole('button',{name:'تصفية',exact:true}).click();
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
   const marketRead=page.waitForResponse(r=>new URL(r.url()).pathname==='/public/stores'&&r.request().method()==='GET');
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
   assert.equal(await page.getByText(/^الفتح المتوقع /).count(),0);
   const weekday=new Intl.DateTimeFormat('en-US',{timeZone:'Asia/Aden',weekday:'short'}).format(new Date());
   const dayIndex=['Sun','Mon','Tue','Wed','Thu','Fri','Sat'].indexOf(weekday);
   assert.ok(dayIndex>=0);
   const nextHours=Array.from({length:7},()=>[]);
   nextHours[(dayIndex+2)%7]=[{opensAt:'12:00',closesAt:'13:00'}];
   const nextSchedule=await saveAvailability({scheduleEnabled:true,weeklyHours:nextHours});
   assert.equal(nextSchedule.status,200);
   latestAvail=await nextSchedule.json();
   const nextDetail=await (await page.request.get(url+'/public/stores/'+storeId)).json();
   assert.equal(typeof nextDetail.nextOpeningAt,'string');
   assert.ok(Date.parse(nextDetail.nextOpeningAt)>Date.now());
   await page.getByRole('button',{name:'تحديث المتجر والعروض',exact:true}).click();
   await page.getByText(/^الفتح المتوقع /).first().waitFor();
   await add(free).click();
   assert.ok(await confirm.isDisabled());
   await page.getByText(/^الفتح المتوقع /).last().waitFor();
   stage='verify saved open hours permit checkout and schedule off preserves the hours';
   const allDayHours=Array.from({length:7},()=>[{opensAt:'00:00',closesAt:'24:00'}]);
   const openSchedule=await saveAvailability({scheduleEnabled:true,weeklyHours:allDayHours});
   assert.equal(openSchedule.status,200,'PUT open schedule status '+openSchedule.status);
   latestAvail=await openSchedule.json();
   assert.equal(latestAvail.openNow,true);
   const storeURL=page.url();
   const storeRead=storeProfile(storeId);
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
    await page.getByText('جارٍ تحديث المتجر والعروض. انتظر قبل تأكيد الطلب.',{exact:true}).waitFor();
    assert.ok(await refreshStore.isDisabled());
    assert.ok(await confirm.isDisabled(),'the retained cart must not permit checkout during refresh');
    assert.deepEqual(checkoutWrites,[]);
   }finally{
    releaseRead();
   }
   await page.getByText('تعذّر عرض المتجر.',{exact:true}).waitFor();
   assert.equal(await confirm.count(),0);
   await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
   await confirm.waitFor();
   assert.equal(page.url(),storeURL);
   assert.equal(await page.getByText('المتجر خارج ساعات العمل المحددة حاليًا',{exact:true}).count(),0);
   await confirm.click({trial:true});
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
   await customerTab('طلباتي');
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
    await page.getByText('تصفّح المتجر',{exact:true}).first().click();
    await page.getByText('المتجر لا يستقبل طلبات جديدة حاليًا',{exact:true}).first().waitFor();
    assert.equal(await storeHours.count(),0);
    await page.getByText('استراحة الغداء',{exact:true}).waitFor();
    await page.getByTestId('store-fulfillment').getByText('الاستلام من المتجر مفعّل',{exact:true}).waitFor();
    assert.equal(await page.getByText('توصيل',{exact:true}).count(),0);
    await add(free).click();
    await page.getByText('المتجر لا يستقبل طلبات جديدة حاليًا.',{exact:true}).waitFor();
    await page.getByText('استراحة الغداء',{exact:true}).nth(1).waitFor();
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
    await page.getByRole('button',{name:'تصفية',exact:true}).click();
    await offersPickup.click();
    await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
    const offersDelivery=page.getByRole('button',{name:'يدعم التوصيل',exact:true});
    await offersDelivery.click();
    assert.equal(await offersPickup.getAttribute('aria-pressed'),'false');
    await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
    await offersDelivery.click();
    assert.equal(await offersDelivery.getAttribute('aria-pressed'),'false');
    await acceptsNow.click();
    await page.getByText('لا توجد متاجر مطابقة.',{exact:true}).waitFor();
    await acceptsNow.click();
    await page.getByRole('button',{name:'تصفّح المتجر',exact:true}).click();
    await confirm.waitFor();
    assert.equal(await free.getByRole('textbox',{name:/^كمية /}).inputValue(),'1');
    await page.getByText('الطلب المجاني يتطلب الاستلام من المتجر، وهو غير متاح حاليًا.',{exact:true}).waitFor();
    assert.ok(await confirm.isDisabled());
    await add(paid).click();
    await page.getByText('الإجمالي 1.50 YER',{exact:true}).waitFor();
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
 }catch(e){throw new Error(stage+' '+(e.stack?.match(/customer-price-browser[.]cjs:[0-9]+/)?.[0]??'')+': '+e.message.split('\n')[0],{cause:e});}
 finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error('Customer price browser',e.name,e.message.split('\n')[0]);process.exitCode=1});
