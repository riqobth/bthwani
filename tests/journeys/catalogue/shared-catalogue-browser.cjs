const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
// Run against the isolated qualification gateway and synthetic accounts.
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {expect}=require('playwright/test');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

async function main(){
 const [url,merchant,operator,storeId,storeName,legacyId,buyer]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 async function login(role,creds,blockImportStorage=false,context=null){
  const sessionContext=context??await browser.newContext({viewport:{width:1280,height:900}});
  const page=await sessionContext.newPage();
  if(blockImportStorage)await page.addInitScript(()=>{
   const get=Storage.prototype.getItem;
   Storage.prototype.getItem=function(key){
    if(key.startsWith('bthwani.merchant.offer-import.v1.'))throw Error('storage unavailable');
    return get.call(this,key);
   };
  });
  await serveFixtureRole(page,url,role);
  await coverage.start(page,role,url);
  await page.goto(url);
  if(context)return page;
  await page.getByLabel('البريد الإلكتروني').fill(creds[0]);
  await page.getByLabel('كلمة المرور').fill(creds[1]);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  return page;
 }
 async function chooseOperatorCategory(page,index=0){
  const select=page.getByRole('combobox',{name:'تصنيف المنتج',exact:true}).nth(index);
  await select.click();
  await select.fill('الألبان والبيض');
  const root=typeof page.page==='function'?page.page():page;
  const option=root.locator('.ant-select-dropdown:visible .ant-select-item-option').filter({hasText:'الألبان والبيض'});
  await expect(option).toBeVisible();
  await select.press('Enter');
  await expect(select).toHaveAttribute('aria-expanded','false');
 }
 async function request(page,path){
  const r=await page.request.get(url+path,{headers:{Origin:url}});
  assert.equal(r.status(),200);return r.json();
 }
 try{
  const op=await login('operator',operator);
  await openOperatorSection(op,'كتالوج المنتجات');
  await op.getByRole('button',{name:'إضافة منتج',exact:true}).click();
  await op.getByLabel('اسم المنتج',{exact:true}).fill('حليب الكتالوج الموحد');
  await op.getByLabel('العلامة التجارية',{exact:true}).fill('علامة اختبار');
  await op.getByLabel('اسم المتغير',{exact:true}).fill('لتر');
  await chooseOperatorCategory(op);
  await op.getByLabel('الباركود',{exact:true}).fill('00000000000017');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'حليب الكتالوج الموحد'}).waitFor();
  await op.getByRole('dialog').waitFor({state:'hidden'});
  await op.getByRole('button',{name:'إضافة منتج',exact:true}).click();
  await op.getByLabel('اسم المنتج',{exact:true}).fill('منتج آخر');
  await op.getByLabel('اسم المتغير',{exact:true}).fill('عبوة');
  await op.getByLabel('الباركود',{exact:true}).fill('00000000000017');
  await op.getByRole('button',{name:'مراجعة المطابقات',exact:true}).click();
  await op.getByText('باركود مستخدم',{exact:true}).waitFor();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await op.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/operator-review.png'});
  await op.getByLabel('الباركود',{exact:true}).fill('');
  await op.getByText('باركود مستخدم',{exact:true}).waitFor({state:'hidden'});
  await op.getByRole('button',{name:'إلغاء',exact:true}).click();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await op.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/operator.png'});
  let m=await login('merchant',merchant);
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
  await m.getByLabel('اسم المنتج أو الباركود').fill('00000000000017');
  await m.getByRole('button',{name:'بحث في الكتالوج',exact:true}).click();
  await m.getByRole('button',{name:/حليب الكتالوج الموحد.*لتر/}).click();
  await m.getByRole('button',{name:'حساب عبوات ثابتة القياس',exact:true}).click();
  await m.getByRole('button',{name:'حجم ثابت',exact:true}).click();
  await m.getByRole('button',{name:'لتر',exact:true}).click();
  await m.getByLabel('مقدار العبوة').fill('٠٫٢٥');
  await m.getByLabel('إجمالي المقدار المتاح').fill('1.75');
  await m.getByLabel('سعر المقدار المرجعي').fill('500');
  await m.getByRole('button',{name:'مل',exact:true}).click();
  await expect(m.getByLabel('مقدار العبوة')).toHaveValue('250');
  await expect(m.getByLabel('إجمالي المقدار المتاح')).toHaveValue('1750');
  await m.getByRole('button',{name:'لتر',exact:true}).click();
  await m.getByText('عدد العبوات: 7',{exact:true}).waitFor();
  await m.getByRole('button',{name:'طول ثابت',exact:true}).click();
  await m.getByRole('button',{name:'متر',exact:true}).click();
  await m.getByLabel('مقدار العبوة').fill('0.5');
  await m.getByLabel('إجمالي المقدار المتاح').fill('3');
  await m.getByLabel('سعر المقدار المرجعي').fill('200');
  await m.getByText('عبوة 500 مم',{exact:true}).waitFor();
  await m.getByText('عدد العبوات: 6',{exact:true}).waitFor();
  await m.getByRole('button',{name:'وزن ثابت',exact:true}).click();
  await m.getByLabel('مقدار العبوة').fill('250');
  await m.getByLabel('إجمالي المقدار المتاح').fill('1750');
  await m.getByLabel('سعر المقدار المرجعي').fill('500');
  await m.getByRole('button',{name:'اعتماد بيانات العبوة',exact:true}).click();
  await expect(m.getByLabel('وحدة البيع')).toHaveValue('عبوة 250 غ');
  await expect(m.getByLabel('وحدة البيع')).toHaveJSProperty('readOnly',true);
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await m.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/merchant.png'});
  let requestId;
  await m.route('**/stores/'+storeId+'/shared-catalogue-offers',async route=>{
   const body=route.request().postDataJSON();
   assert.deepEqual(body.measurement,{kind:'mass',baseAmount:250,availableBase:1750,rateMinor:500});
   requestId=body.requestId;
   const response=await route.fetch();assert.equal(response.status(),200);
   await route.abort('failed');
  },{times:1});
  await m.getByRole('button',{name:'إضافة إلى المتجر',exact:true}).click();
  await m.getByText('لم تتأكد النتيجة. أعد تأكيد العملية نفسها لاستعادة نتيجتها.').waitFor();
  await coverage.checkpoint(m);await m.reload();
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
  let retryId;
  await m.route('**/stores/'+storeId+'/shared-catalogue-offers',async route=>{
   const body=route.request().postDataJSON();
   assert.deepEqual(body.measurement,{kind:'mass',baseAmount:250,availableBase:1750,rateMinor:500});
   retryId=body.requestId;await route.continue();
  },{times:1});
  const retry=m.waitForResponse(r=>r.url().endsWith('/shared-catalogue-offers')&&r.request().method()==='POST');
  await m.getByRole('button',{name:/إعادة تأكيد إضافة المتغير/}).click();
  assert.equal((await retry).status(),200);
  await m.getByText('حليب الكتالوج الموحد · لتر',{exact:true}).waitFor();
  assert.equal(retryId,requestId);
  const before=await request(m,'/stores/'+storeId+'/items');
  assert.equal(before.filter(x=>x.title==='حليب الكتالوج الموحد · لتر'&&x.priceMinor===125&&x.stockQty===7&&x.sharedVariantId).length,1);
  await m.getByRole('button',{name:'معاينة توفر الحزمة',exact:true}).click();
  const preview=m.getByRole('button',{name:'حساب توفر الحزمة',exact:true});
  await m.getByRole('button',{name:/إضافة للحزمة — حليب الكتالوج الموحد/}).click();
  await m.route('**/bundle-availability/preview',route=>route.fulfill({status:503}),{times:1});
  await preview.click();
  await m.getByText('تعذّر حساب التوفر. حدّث الكتالوج أو أعد المحاولة.').waitFor();
  await preview.click();
  await m.getByText('عدد الحزم الممكنة حاليًا · 7',{exact:true}).waitFor();
  const itemId=before.find(x=>x.title==='حليب الكتالوج الموحد · لتر').id;
  await m.getByLabel('الكمية لكل حزمة — '+itemId).fill('٢');
  await m.getByText('عدد الحزم الممكنة حاليًا · 7',{exact:true}).waitFor({state:'hidden'});
  await preview.click();
  await m.getByText('عدد الحزم الممكنة حاليًا · 3',{exact:true}).waitFor();
  await m.getByLabel('اسم مسودة الحزمة').fill('حزمة الحليب');
  let recipeRequest;
  await m.route('**/stores/'+storeId+'/bundle-recipes',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   recipeRequest=route.request().postDataJSON();
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await m.getByRole('button',{name:'حفظ مسودة الحزمة',exact:true}).click();
  await m.getByText('لم تتأكد النتيجة. أعد تأكيد المسودة نفسها لاستعادة النتيجة.').waitFor();
  await coverage.checkpoint(m);await m.reload();
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'معاينة توفر الحزمة',exact:true}).click();
  let retried;
  await m.route('**/stores/'+storeId+'/bundle-recipes',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   retried=route.request().postDataJSON();await route.continue();
  },{times:1});
  await m.getByRole('button',{name:'إعادة تأكيد المسودة',exact:true}).click();
  await m.getByText('حُفظت مسودة الحزمة.',{exact:true}).waitFor();
  assert.deepEqual(retried,recipeRequest);
  await m.getByRole('button',{name:'عرض المسودات المحفوظة',exact:true}).click();
  await m.getByRole('button',{name:'فتح مكونات حزمة الحليب',exact:true}).waitFor();
  await m.getByRole('button',{name:'فتح مكونات حزمة الحليب',exact:true}).click();
  await m.getByRole('button',{name:'حساب توفر الحزمة',exact:true}).click();
  await m.getByText('عدد الحزم الممكنة حاليًا · 3',{exact:true}).waitFor();
  await m.getByRole('button',{name:'إدارة نشر حزمة الحليب',exact:true}).click();
  let publicationRequest;
  await m.route('**/bundle-recipes/*/publication',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   publicationRequest=route.request().postDataJSON();
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await m.getByRole('button',{name:'نشر الحزمة',exact:true}).click();
  await m.getByText('لم تتأكد النتيجة. أعد تأكيد تغيير النشر نفسه.').waitFor();
  await coverage.checkpoint(m);await m.reload();
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'معاينة توفر الحزمة',exact:true}).click();
  await m.getByRole('button',{name:'استعادة محاولة النشر',exact:true}).click();
  let publicationRetry;
  await m.route('**/bundle-recipes/*/publication',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   publicationRetry=route.request().postDataJSON();await route.continue();
  },{times:1});
  await m.getByRole('button',{name:'إعادة تأكيد تغيير النشر',exact:true}).click();
  await m.getByText('المسودة منشورة',{exact:true}).waitFor();
  assert.deepEqual(publicationRetry,publicationRequest);
  const customer=await browser.newPage({viewport:{width:1280,height:900}});
  await customer.clock.install();
  await serveFixtureRole(customer,url,'customer');
  await coverage.start(customer,'customer',url);
  await customer.goto(url+'/store/'+storeId);
  await customer.getByRole('button',{name:'حسابي',exact:true}).click();
  await customer.getByLabel('البريد الإلكتروني').fill(buyer[0]);
  await customer.getByLabel('كلمة المرور').fill(buyer[1]);
  await customer.getByRole('button',{name:'دخول',exact:true}).click();
  await customer.getByText('تسجيل الخروج',{exact:true}).waitFor();
  const offer=before.find(x=>x.id===itemId);
  const orderResponse=await customer.request.post(url+'/orders',{headers:{Origin:url,'X-BTHWANI-Pack-Measurement':'v1'},
   data:{requestId:require('node:crypto').randomUUID(),storeId,items:[{itemId,quantity:2,
    expected:{title:offer.title,unit:offer.unit,priceMinor:offer.priceMinor,currency:offer.currency}}]}});
  assert.equal(orderResponse.status(),200);
  const order=await orderResponse.json();
  assert.deepEqual(order.items[0].packMeasurement,{kind:'mass',baseAmount:250});
  const legacyOrder=await request(customer,'/orders/'+order.id);
  assert.equal(legacyOrder.items[0].packMeasurement,undefined);
  await customer.goto(url+'/?order='+order.id);
  await customer.getByTestId('customer-order-receipt').getByText(/إجمالي القياس 500 غ/).waitFor();
  const merchantOrder=await m.request.get(url+'/stores/'+storeId+'/orders/'+order.id,{headers:{Origin:url,'X-BTHWANI-Pack-Measurement':'v1'}});
  assert.equal(merchantOrder.status(),200);
  assert.deepEqual((await merchantOrder.json()).items[0].packMeasurement,{kind:'mass',baseAmount:250});
  const operatorItems=await op.request.get(url+'/operator/orders/'+order.id+'/items',{headers:{Origin:url,'X-BTHWANI-Pack-Measurement':'v1'}});
  assert.equal(operatorItems.status(),200);
  assert.deepEqual((await operatorItems.json()).items[0].packMeasurement,{kind:'mass',baseAmount:250});
  const cancelled=await customer.request.post(url+'/orders/'+order.id+'/cancel',{headers:{Origin:url,'X-BTHWANI-Pack-Measurement':'v1'},data:{revision:order.revision}});
  assert.equal(cancelled.status(),200);
  const currentPack=(await request(m,'/stores/'+storeId+'/items')).find(item=>item.id===itemId);
  const reduced=await m.request.put(url+'/stores/'+storeId+'/items/'+itemId,{headers:{Origin:url},data:{
   revision:currentPack.revision,title:currentPack.title,unit:currentPack.unit,priceMinor:currentPack.priceMinor,
   currency:currentPack.currency,stockQty:1,available:currentPack.available}});
  assert.equal(reduced.status(),200);
  await customer.goto(url+'/?orders=1');
  await customer.getByRole('button',{name:'الطلبات السابقة',exact:true}).click();
  const historical=customer.getByTestId('customer-history-order-'+order.id);
  const lookupRequests=[];
  const recordLookup=request=>{
   const address=new URL(request.url());
   if(address.pathname==='/public/stores/'+storeId+'/items')lookupRequests.push(address);
  };
  customer.on('request',recordLookup);
  await historical.getByRole('button',{name:'مراجعة إعادة الطلب',exact:true}).click();
  await customer.getByText('مراجعة إعادة الطلب '+order.id,{exact:true}).waitFor();
  await customer.getByText('إجمالي القياس 500 غ',{exact:true}).waitFor();
  customer.off('request',recordLookup);
  assert.equal(lookupRequests.length,1);
  assert.equal(lookupRequests[0].searchParams.get('itemIds'),String(itemId));
  const refreshReview=customer.getByRole('button',{name:'تحديث توفر المنتجات',exact:true});
  const confirmReview=customer.getByRole('button',{name:'تأكيد الإضافة إلى السلة',exact:true});
  const lookupRoute=url=>url.pathname==='/public/stores/'+storeId+'/items'&&url.searchParams.has('itemIds');
  await customer.route(lookupRoute,route=>route.fulfill({status:503,body:'unavailable'}));
  await refreshReview.click();
  await customer.getByText('تعذر تحديث منتجات المتجر.',{exact:true}).waitFor();
  await expect(confirmReview).toBeDisabled();
  await customer.unroute(lookupRoute);
  const reducedPack=await reduced.json();
  const updateStock=async(revision,stockQty)=>{
   const response=await m.request.put(url+'/stores/'+storeId+'/items/'+itemId,{headers:{Origin:url},data:{
    revision,title:currentPack.title,unit:currentPack.unit,priceMinor:currentPack.priceMinor,
    currency:currentPack.currency,stockQty,available:currentPack.available}});
   assert.equal(response.status(),200);
   return response.json();
  };
  const emptyPack=await updateStock(reducedPack.revision,0);
  await refreshReview.click();
  await customer.getByText('الصنف غير متاح حاليًا.',{exact:true}).waitFor();
  await expect(confirmReview).toBeDisabled();
  const availablePack=await updateStock(emptyPack.revision,1);
  await refreshReview.click();
  await customer.getByText('الكمية السابقة تتجاوز المتاح. راجع الكمية المقترحة.',{exact:true}).waitFor();
  let releaseDelayed,startedDelayed;
  const started=new Promise(resolve=>{startedDelayed=resolve});
  const release=new Promise(resolve=>{releaseDelayed=resolve});
  let firstLookup=true;
  const delayedHandler=async route=>{
   if(!firstLookup){await route.continue();return}
   firstLookup=false;startedDelayed();await release;
   await route.fulfill({status:503,body:'old response'});
  };
  await customer.route(lookupRoute,delayedHandler);
  await refreshReview.click();
  await started;
  await customer.evaluate(()=>{
   Object.defineProperty(document,'visibilityState',{configurable:true,value:'hidden'});
   document.dispatchEvent(new Event('visibilitychange'));
  });
  await confirmReview.waitFor({state:'hidden'});
  const staleResponse=customer.waitForResponse(response=>lookupRoute(new URL(response.url()))&&response.status()===503);
  releaseDelayed();
  await staleResponse;
  await customer.evaluate(()=>{
   Object.defineProperty(document,'visibilityState',{configurable:true,value:'visible'});
   document.dispatchEvent(new Event('visibilitychange'));
   delete document.visibilityState;
  });
  await customer.unroute(lookupRoute,delayedHandler);
  await historical.getByRole('button',{name:'مراجعة إعادة الطلب',exact:true}).click();
  await customer.getByText('الكمية السابقة تتجاوز المتاح. راجع الكمية المقترحة.',{exact:true}).waitFor();
  await expect(confirmReview).toBeEnabled();
  const quantity=customer.getByLabel('كمية الإضافة · '+currentPack.title,{exact:true});
  await expect(quantity).toHaveValue('1');
  await quantity.fill('2');
  const confirmReorder=customer.getByRole('button',{name:'تأكيد الإضافة إلى السلة',exact:true});
  await expect(confirmReorder).toBeDisabled();
  await quantity.fill('1');
  await confirmReorder.click();
  await customer.getByTestId(/^cart-line-/).first().waitFor();
  await customer.goto(url+'/?orders=1');
  await customer.getByRole('button',{name:'الطلبات السابقة',exact:true}).click();
  await customer.getByTestId('customer-history-order-'+order.id)
   .getByRole('button',{name:'مراجعة إعادة الطلب',exact:true}).click();
  await customer.getByText('لا يمكن إضافة المزيد من هذا الصنف إلى السلة الحالية. راجع الكمية أو تفاصيل الصنف في السلة.',{exact:true}).waitFor();
  await expect(customer.getByRole('button',{name:'تأكيد الإضافة إلى السلة',exact:true})).toBeDisabled();
  await customer.getByRole('button',{name:'إغلاق المراجعة',exact:true}).click();
  const restored=await m.request.put(url+'/stores/'+storeId+'/items/'+itemId,{headers:{Origin:url},data:{
   revision:availablePack.revision,title:availablePack.title,unit:availablePack.unit,priceMinor:availablePack.priceMinor,
   currency:availablePack.currency,stockQty:currentPack.stockQty,available:availablePack.available}});
  assert.equal(restored.status(),200);
  await customer.goto(url+'/?cart=1');
  const basketReads=[];
  const recordBasket=request=>{
   const address=new URL(request.url());
   if(address.pathname==='/public/stores/'+storeId+'/items')basketReads.push(address);
  };
  customer.on('request',recordBasket);
  await customer.getByRole('button',{name:'مراجعة سلال المتاجر',exact:true}).click();
  await customer.getByTestId('basket-review-'+storeId).getByText(/مجموع أصناف المتجر/).waitFor();
  customer.off('request',recordBasket);
  assert.ok(basketReads.length>=1);
  assert.ok(basketReads.every(address=>address.searchParams.get('itemIds')===String(itemId)),
   'basket review must only request its own offer IDs');
  console.log('PASS typed pack snapshot is read by Customer, Merchant and Operator with legacy compatibility');
  await customer.goto(url+'/store/'+storeId);
  const packCard=customer.getByTestId('market-offer-'+itemId);
  await packCard.getByLabel('إضافة '+currentPack.title,{exact:true}).click();
  const cartLine=customer.getByTestId('cart-line-'+itemId);
  await cartLine.getByText(currentPack.title+' × 2 '+currentPack.unit,{exact:true}).waitFor();
  const orderWrites=[];
  const recordOrder=request=>{if(new URL(request.url()).pathname==='/orders'&&request.method()!=='GET')orderWrites.push(request.url())};
  customer.on('request',recordOrder);
  await customer.getByRole('button',{name:'مقارنة الميزانية',exact:true}).click();
  await customer.getByLabel('ميزانية الأصناف',{exact:true}).fill('1.25');
  await customer.getByRole('button',{name:'مقارنة الأسعار الحالية',exact:true}).click();
  await customer.getByText(/تتجاوز السلة الميزانية بمقدار/).waitFor();
  await customer.getByRole('button',{name:'اقتراح سلة ضمن الميزانية',exact:true}).click();
  const proposed=customer.getByLabel('الكمية المقترحة · '+currentPack.title+' · '+itemId,{exact:true});
  await expect(proposed).toHaveValue('1');
  await proposed.fill('2');
  const apply=customer.getByRole('button',{name:'تطبيق السلة المقترحة',exact:true});
  await expect(apply).toBeDisabled();
  await proposed.fill('١');
  await customer.evaluate(()=>{
   const set=Storage.prototype.setItem,remove=Storage.prototype.removeItem;
   globalThis.restoreCartStorage=()=>{Storage.prototype.setItem=set;Storage.prototype.removeItem=remove};
   Storage.prototype.setItem=function(key,value){if(key==='bthwani.customer.cart.v1')throw Error('blocked');return set.call(this,key,value)};
   Storage.prototype.removeItem=function(key){if(key==='bthwani.customer.cart.v1')throw Error('blocked');return remove.call(this,key)};
  });
  await apply.click();
  await customer.getByText('تغيرت السلة أو تعذر حفظها. راجع السلة الحالية.',{exact:true}).waitFor();
  await cartLine.getByText(currentPack.title+' × 2 '+currentPack.unit,{exact:true}).waitFor();
  await customer.evaluate(()=>globalThis.restoreCartStorage());
  await apply.click();
  await cartLine.getByText(currentPack.title+' × 1 '+currentPack.unit,{exact:true}).waitFor();
  assert.deepEqual(orderWrites,[]);
  customer.off('request',recordOrder);
  await customer.getByRole('button',{name:'إضافة حزمة حزمة الحليب',exact:true}).click();
  await customer.getByText('أُضيفت مكونات الحزمة للسلة.',{exact:true}).waitFor();
  await coverage.checkpoint(customer);
  await m.getByRole('button',{name:'سحب نشر الحزمة',exact:true}).click();
  await m.getByText('المسودة غير منشورة',{exact:true}).waitFor();
  const bundleButton=customer.getByRole('button',{name:'إضافة حزمة حزمة الحليب',exact:true});
  // Withdrawal must reach an already open Store without a manual reload.
  await customer.clock.fastForward(31000);
  await bundleButton.waitFor({state:'hidden',timeout:10000});
  const visibility=async state=>{
   await customer.evaluate(state=>{
    Object.defineProperty(document,'visibilityState',{configurable:true,value:state});
    document.dispatchEvent(new Event('visibilitychange'));
   },state);
  }
  const publicBundles=await request(customer,'/public/stores/'+storeId+'/bundle-recipes');
  assert.deepEqual(publicBundles,[]);
  const failedRoute=route=>route.fulfill({status:503});
  await customer.route('**/public/stores/'+storeId+'/bundle-recipes*',failedRoute);
  await visibility('hidden');
  const failedRefresh=customer.waitForResponse(r=>r.url().includes('/public/stores/'+storeId+'/bundle-recipes')&&r.status()===503,{timeout:10000});
  await visibility('visible');
  await failedRefresh;
  await customer.getByText('تعذّر تحميل الحزم.',{exact:true}).waitFor();
  await customer.unroute('**/public/stores/'+storeId+'/bundle-recipes*',failedRoute);
  await customer.getByRole('button',{name:'إعادة تحميل الحزم',exact:true}).click();
  await customer.getByText('تعذّر تحميل الحزم.',{exact:true}).waitFor({state:'hidden'});
  const recipes=await request(m,'/stores/'+storeId+'/bundle-recipes');
  const recipe=recipes.find(row=>row.name==='حزمة الحليب');
  assert.ok(recipe);
  const publicationPath='/stores/'+storeId+'/bundle-recipes/'+recipe.id+'/publication';
  const state=await request(m,publicationPath);
  const setPublished=async (revision,published)=>{
   const response=await m.request.post(url+publicationPath,{headers:{Origin:url},data:{
    requestId:require('node:crypto').randomUUID(),expectedRevision:revision,published}});
   assert.equal(response.status(),200);
  };
  await setPublished(state.revision,true);
  await visibility('hidden');await visibility('visible');
  await bundleButton.waitFor();
  // A response captured before withdrawal must not restore a backgrounded view.
  let releaseRead,readCaptured;
  const captured=new Promise(resolve=>{readCaptured=resolve});
  const heldBundleRead=new Promise(resolve=>{releaseRead=resolve});
  await customer.route('**/public/stores/'+storeId+'/bundle-recipes*',async route=>{
   const response=await route.fetch();
   readCaptured();await heldBundleRead;await route.fulfill({response});
  },{times:1});
  await visibility('hidden');await visibility('visible');
  await captured;
  await visibility('hidden');
  await bundleButton.waitFor({state:'hidden'});
  await setPublished(state.revision+1,false);
  const fresh=customer.waitForResponse(r=>r.url().includes('/public/stores/'+storeId+'/bundle-recipes')&&r.status()===200);
  await visibility('visible');assert.deepEqual(await (await fresh).json(),[]);
  const late=customer.waitForResponse(r=>r.url().includes('/public/stores/'+storeId+'/bundle-recipes')&&r.status()===200);
  releaseRead();assert.equal((await (await late).json())[0].id,recipe.id);
  await customer.clock.runFor(100);
  assert.equal(await bundleButton.count(),0);

  await coverage.finish(customer);
  await customer.close();
  await m.getByRole('button',{name:'معاينة توفر الحزمة',exact:true}).click();
  await op.getByRole('row').filter({hasText:'حليب الكتالوج الموحد'}).getByRole('button',{name:'تعديل المنتج'}).click();
  await op.getByLabel('اسم المنتج',{exact:true}).fill('حليب محدث');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'حليب محدث'}).waitFor();
  const after=await request(m,'/stores/'+storeId+'/items');
  assert.equal(after.filter(x=>x.title==='حليب محدث · لتر'&&x.priceMinor===125&&x.stockQty===7).length,1);
  await op.getByRole('row').filter({hasText:'حليب محدث'}).getByRole('button',{name:'تعديل المتغير'}).click();
  await op.getByLabel('اسم المتغير',{exact:true}).fill('عبوة لتر');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'عبوة لتر'}).waitFor();
  const corrected=await request(m,'/stores/'+storeId+'/items');
  assert.equal(corrected.filter(x=>x.title==='حليب محدث · عبوة لتر'&&x.priceMinor===125&&x.stockQty===7).length,1);
  await op.getByRole('row').filter({hasText:'عبوة لتر'}).getByRole('button',{name:'المتاجر المرتبطة'}).click();
  await op.getByRole('row').filter({hasText:storeName}).waitFor();
  await op.getByRole('dialog').getByRole('button',{name:'إغلاق',exact:true}).last().click();
  await op.getByRole('row').filter({hasText:'عبوة لتر'}).getByRole('button',{name:'إضافة متغير'}).click();
  await op.getByLabel('اسم المتغير',{exact:true}).fill('نصف لتر');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'نصف لتر'}).waitFor();
  await op.getByRole('row').filter({hasText:'عبوة لتر'}).getByRole('button',{name:'صورة المتغير'}).click();
  await op.getByRole('dialog').locator('input[type=file]').setInputFiles({name:'sample.png',mimeType:'image/png',
   buffer:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEUlEQVR4nGP4z8AARGDiPwMAHfAD/aAzCYkAAAAASUVORK5CYII=','base64')});
  const imageResponse=op.waitForResponse(r=>r.url().includes('/operator/catalogue/variants/')&&r.url().endsWith('/image')&&r.request().method()==='PUT');
  await op.getByRole('button',{name:'حفظ الصورة',exact:true}).click();
  assert.equal((await imageResponse).status(),200);
  await op.getByText('تم حفظ الصورة.',{exact:true}).waitFor();
  await op.getByRole('dialog').getByRole('button',{name:'إغلاق',exact:true}).last().click();
  assert.equal(await m.getByRole('button',{name:'إضافة منتج',exact:true}).count(),0);
  await op.getByRole('button',{name:'مراجعة هويات المتاجر السابقة',exact:true}).click();
  const legacy=op.getByRole('row').filter({hasText:'حليب قديم'});
  await legacy.getByRole('button',{name:'مراجعة الربط',exact:true}).click();
  const dialog=op.getByRole('dialog');
  await dialog.locator('input').fill('حليب محدث');
  await dialog.getByRole('button',{name:/^بحث$/}).click();
  await dialog.getByRole('button',{name:/حليب محدث.*نصف لتر/}).click();
  try{await dialog.getByRole('button',{name:'تأكيد الربط',exact:true}).click({timeout:8000})}
  catch(e){console.error('Legacy dialog',await op.getByRole('dialog').allTextContents());throw e}
  await legacy.waitFor({state:'hidden'});
  const migrated=(await request(m,'/stores/'+storeId+'/items')).find(x=>x.id===legacyId);
  assert.equal(migrated.title,'حليب محدث · نصف لتر');assert.equal(migrated.priceMinor,240);assert.equal(migrated.stockQty,4);
  await op.getByRole('button',{name:'استيراد هويات CSV',exact:true}).click();
  const importer=op.getByRole('dialog');
  await importer.locator('textarea').fill('title,brand,label,gtin\nعصير اختبار,علامة اختبار,عبوة,\n\n');
  await importer.getByRole('button',{name:'معاينة الصفوف',exact:true}).click();
  await expect(importer.getByText('اختر تصنيفًا صالحًا لكل صف قبل الإضافة.')).toBeVisible();
  await chooseOperatorCategory(importer);
  await importer.getByRole('button',{name:'إضافة الهويات الجديدة',exact:true}).click();
  await importer.getByText('أُضيف',{exact:true}).waitFor();
  await importer.getByRole('button',{name:'إغلاق',exact:true}).last().click();
  // Verify partial-failure pinpointing and retry skipping already-added rows.
  await op.getByRole('button',{name:'استيراد هويات CSV',exact:true}).click();
  const recoveryImporter=op.getByRole('dialog');
  await recoveryImporter.locator('textarea').fill('title,brand,label,gtin,category\nشاي أول,علامة أ,عبوة,,الأغذية والمشروبات / المشروبات\nشاي ثاني,علامة ب,عبوة,,الأغذية والمشروبات / المشروبات');
  await recoveryImporter.getByRole('button',{name:'معاينة الصفوف',exact:true}).click();
  const attempts=[];
  await op.route('**/operator/catalogue/products',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   const body=route.request().postDataJSON();
   if(body.title==='شاي ثاني'){
    attempts.push(body);
    if(attempts.length===1){
     const response=await route.fetch();assert.equal(response.status(),200);
     return route.abort('failed');
    }
   }
   return route.continue();
  });
  await recoveryImporter.getByRole('button',{name:'إضافة الهويات الجديدة',exact:true}).click();
  await recoveryImporter.getByText('توقف هنا',{exact:true}).waitFor();
  await recoveryImporter.getByText('لم تتأكد بعض النتائج. أعد المحاولة لاستعادة العمليات بالمرجع نفسه.',{exact:true}).waitFor();
  await recoveryImporter.getByRole('button',{name:'إضافة الهويات الجديدة',exact:true}).click();
  await recoveryImporter.getByText('اكتملت المراجعة. راجع الصفوف التي تحتاج مطابقة يدوية.',{exact:true}).waitFor();
  await expect(recoveryImporter.getByText('أُضيف',{exact:true})).toHaveCount(2);
  assert.equal(attempts.length,2);assert.deepEqual(attempts[0],attempts[1]);
  await op.unroute('**/operator/catalogue/products');
  await recoveryImporter.getByRole('button',{name:'إغلاق',exact:true}).last().click();
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
  await m.getByRole('button',{name:'اقتراح منتج ومتابعة الاقتراحات',exact:true}).click();
  await m.getByRole('button',{name:'الأغذية والمشروبات / الوجبات الجاهزة',exact:true}).click();
  await m.getByLabel('اسم المنتج المقترح').fill('خبز خاص بالمتجر');
  await m.getByLabel('العلامة التجارية المقترحة').fill('مخبز الاختبار');
  await m.getByLabel('المتغير أو الحجم المقترح').fill('حبة');
  let proposalRequest;
  await m.route('**/catalogue-proposals',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   proposalRequest=route.request().postDataJSON().requestId;
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await m.getByRole('button',{name:'إرسال الاقتراح',exact:true}).click();
  await m.getByText('لم تتأكد النتيجة. أعد تأكيد الاقتراح نفسه.').waitFor();
  await coverage.checkpoint(m);await m.reload();
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
  await m.getByRole('button',{name:'اقتراح منتج ومتابعة الاقتراحات',exact:true}).click();
  let retryProposal;
  await m.route('**/catalogue-proposals',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   retryProposal=route.request().postDataJSON().requestId;await route.continue();
  },{times:1});
  await m.getByRole('button',{name:'إعادة تأكيد الاقتراح',exact:true}).click();
  await m.getByText('أُرسل الاقتراح للمراجعة.').waitFor();
  assert.equal(retryProposal,proposalRequest);
  await coverage.checkpoint(op);await op.reload();await openOperatorSection(op,'كتالوج المنتجات');
  await op.getByRole('tab',{name:'اقتراحات المنتجات',exact:true}).click();
  let proposalRow=op.getByRole('row').filter({hasText:'خبز خاص بالمتجر'});
  await proposalRow.getByRole('button',{name:'مراجعة',exact:true}).click();
  await op.getByRole('button',{name:'اعتماد وإنشاء',exact:true}).click();
  await proposalRow.waitFor({state:'hidden'});
  await op.getByRole('button',{name:'جميع الاقتراحات',exact:true}).click();
  await proposalRow.getByRole('button',{name:'الصورة',exact:true}).click();
  await op.getByText('يدير التاجر صورة المنتج الخاص بالمتجر.',{exact:true}).waitFor();
  assert.equal(await op.getByRole('button',{name:'حفظ الصورة',exact:true}).count(),0);
  await op.getByRole('dialog').getByRole('button',{name:'إغلاق',exact:true}).last().click();
  await op.getByRole('button',{name:'قيد المراجعة',exact:true}).click();
  await m.getByRole('button',{name:'تحديث الاقتراحات',exact:true}).click();
  await m.getByRole('button',{name:'استخدام المنتج المعتمد',exact:true}).click();
  await m.getByText('خاص بمتجرك',{exact:true}).first().waitFor();
  await m.getByLabel('السعر بالوحدة الصغرى للعملة').fill('90');
  await m.getByLabel('المخزون الأولي').fill('4');
  const added=m.waitForResponse(r=>r.url().endsWith('/shared-catalogue-offers')&&r.request().method()==='POST');
  await m.getByRole('button',{name:'إضافة إلى المتجر',exact:true}).click();
  assert.equal((await added).status(),200);
  await m.getByRole('button',{name:/^تحرير العرض — .*خبز خاص بالمتجر/}).first().click();
  const imageChooser=m.waitForEvent('filechooser');
  await m.getByRole('button',{name:'اختيار صورة المنتج',exact:true}).click();
  await (await imageChooser).setFiles({name:'synthetic.png',mimeType:'image/png',
   buffer:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEUlEQVR4nGP4z8AARGDiPwMAHfAD/aAzCYkAAAAASUVORK5CYII=','base64')});
  await m.getByRole('button',{name:'أؤكد حق استخدام الصورة للمتجر',exact:true}).click();
  await m.getByLabel('مرجع حق الاستخدام').fill('Synthetic promotion fixture');
  await m.getByRole('button',{name:'حفظ صورة المنتج',exact:true}).click();
  await m.getByText('حُفظت صورة المنتج.',{exact:true}).waitFor();
  await m.getByRole('button',{name:'إلغاء التحرير',exact:true}).click();
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
  await m.getByLabel('اسم المنتج أو الباركود').fill('خبز خاص بالمتجر');
  await m.getByRole('button',{name:'بحث في الكتالوج',exact:true}).click();
  await m.getByRole('button',{name:/خاص بمتجرك.*خبز خاص بالمتجر/}).click();
  await m.getByRole('button',{name:'أؤكد حصولي على موافقة أصحاب الحقوق للنشر',exact:true}).click();
  await m.getByRole('button',{name:'طلب نشر المنتج كمشترك',exact:true}).click();
  await m.getByText('أُرسل طلب نشر المنتج للمراجعة.').waitFor();
  await coverage.checkpoint(op);await op.reload();await openOperatorSection(op,'كتالوج المنتجات');
  await op.getByRole('tab',{name:'اقتراحات المنتجات',exact:true}).click();
  proposalRow=op.getByRole('row').filter({hasText:'خبز خاص بالمتجر'}).filter({hasText:'قيد المراجعة'});
  let releaseImage;
  const imageGate=new Promise(resolve=>{releaseImage=resolve});
  await op.route('**/operator/catalogue/variants/*/image',async route=>{await imageGate;await route.continue()});
  const imageRequested=op.waitForRequest(r=>r.url().includes('/operator/catalogue/variants/')&&r.url().endsWith('/image'));
  await proposalRow.getByRole('button',{name:'مراجعة',exact:true}).click();
  await imageRequested;
  await expect(op.getByRole('button',{name:'اعتماد النشر',exact:true})).toBeDisabled();
  releaseImage();
  await op.getByText('طلب نشر المنتج الخاص بجميع متغيراته وصوره',{exact:true}).waitFor();
  await op.getByAltText('صورة المتغير المطلوب نشرها').waitFor();
  const imageWidth=await op.getByAltText('صورة المتغير المطلوب نشرها').evaluate(async image=>{
   await image.decode();return image.naturalWidth;
  });
  assert.ok(imageWidth>0);
  await op.getByRole('button',{name:'اعتماد النشر',exact:true}).click({trial:true});
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await op.screenshot({
   path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/promotion-review.png',animations:'disabled'
  });
  await op.getByRole('button',{name:'اعتماد النشر',exact:true}).click();
  await proposalRow.waitFor({state:'hidden'});
  await m.getByRole('button',{name:'تحديث الاقتراحات',exact:true}).click();
  const published=await request(m,'/stores/'+storeId+'/shared-catalogue?q='+encodeURIComponent('خبز خاص بالمتجر')+'&after=0');
  assert.equal(published.length,1);assert.equal(published[0].scopeStoreId,null);
  await m.getByRole('button',{name:'مشترك للمتاجر',exact:true}).click();
  await m.getByRole('button',{name:'الأغذية والمشروبات / الوجبات الجاهزة',exact:true}).click();
  await m.getByLabel('اسم المنتج المقترح').fill('منتج بباركود مختلف');
  await m.getByLabel('المتغير أو الحجم المقترح').fill('عبوة');
  await m.getByLabel('الباركود المقترح').fill('00000000000024');
  await m.getByRole('button',{name:'إرسال الاقتراح',exact:true}).click();
  await m.getByText('أُرسل الاقتراح للمراجعة.').waitFor();
  await coverage.checkpoint(op);await op.reload();await openOperatorSection(op,'كتالوج المنتجات');
  await op.getByRole('tab',{name:'اقتراحات المنتجات',exact:true}).click();
  await op.getByRole('row').filter({hasText:'منتج بباركود مختلف'}).getByRole('button',{name:'مراجعة',exact:true}).click();
  const review=op.getByRole('dialog');
  await review.locator('input').fill('حليب محدث');
  await review.locator('input').press('Enter');
  const mismatch=review.getByRole('button',{name:/عبوة لتر.*باركود غير مطابق/});
  await mismatch.waitFor();await expect(mismatch).toBeDisabled();
  await expect(review.getByRole('button',{name:'ربط بالمحدد',exact:true})).toBeDisabled();
  await coverage.checkpoint(m);await m.reload();
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'معاينة توفر الحزمة',exact:true}).click();
  await m.getByRole('button',{name:'عرض المسودات المحفوظة',exact:true}).click();
  await m.getByRole('button',{name:'تجميع الحزمة حزمة الحليب',exact:true}).click();
  await m.getByLabel('البحث عن عرض الناتج').fill(String(legacyId));
  await m.getByRole('button',{name:new RegExp('ناتج التجميع.*'+legacyId)}).click();
  await m.getByRole('button',{name:'مراجعة التجميع',exact:true}).click();
  let assemblyRequest;
  await m.route('**/stores/'+storeId+'/bundle-assemblies',async route=>{
   assemblyRequest=route.request().postDataJSON();
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await m.getByRole('button',{name:'تأكيد تسجيل التجميع',exact:true}).click();
  await m.getByText('لم تتأكد النتيجة. أعد تأكيد محاولة التجميع نفسها.').waitFor();
  await coverage.checkpoint(m);await m.reload();
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'معاينة توفر الحزمة',exact:true}).click();
  let assemblyRetry;
  await m.route('**/stores/'+storeId+'/bundle-assemblies',async route=>{
   assemblyRetry=route.request().postDataJSON();await route.continue();
  },{times:1});
  const assembled=m.waitForResponse(r=>r.url().endsWith('/bundle-assemblies')&&r.request().method()==='POST');
  await m.getByRole('button',{name:'إعادة تأكيد التجميع',exact:true}).click();
  const assemblyResponse=await assembled;assert.equal(assemblyResponse.status(),200);
  const assemblyReceipt=await assemblyResponse.json();
  assert.deepEqual(assemblyRetry,assemblyRequest);
  assert.equal(assemblyReceipt.outputItemId,legacyId);
  assert.equal(assemblyReceipt.movements.length,2);
  const assembledItems=await request(m,'/stores/'+storeId+'/items');
  assert.equal(assembledItems.find(x=>x.id===legacyId).stockQty,5);
  assert.equal(assembledItems.find(x=>x.id===itemId).stockQty,5);
  // Import two new offers and lose the second response after the server commits.
  await coverage.checkpoint(op);await op.reload();await openOperatorSection(op,'كتالوج المنتجات');
  for(const [name,code] of [['أرز الاستيراد','00000000000031'],['سكر الاستيراد','00000000000048']]){
   await op.getByRole('button',{name:'إضافة منتج',exact:true}).click();
   await op.getByLabel('اسم المنتج',{exact:true}).fill(name);
   await op.getByLabel('اسم المتغير',{exact:true}).fill('كيس');
   await chooseOperatorCategory(op);
   await op.getByLabel('الباركود',{exact:true}).fill(code);
   await op.getByRole('button',{name:'حفظ',exact:true}).click();
   await op.getByRole('row').filter({hasText:name}).waitFor();
   await op.getByRole('dialog').waitFor({state:'hidden'});
  }
  await op.getByRole('tab',{name:'التصنيفات',exact:true}).click();
  await op.getByRole('button',{name:'إضافة تصنيف',exact:true}).click();
  const categoryEditor=op.getByRole('dialog').filter({has:op.getByLabel('الاسم العربي',{exact:true})});
  await categoryEditor.getByLabel('الاسم العربي',{exact:true}).fill('حبوب');
  await categoryEditor.getByRole('button',{name:'إضافة اسم بديل',exact:true}).click();
  await categoryEditor.getByLabel('اسم بديل',{exact:true}).fill('أرز');
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await op.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/category-editor.png'});
  let categoryRequest;
  await op.route('**/operator/catalogue/categories',async route=>{
   if(route.request().method()!=='POST'){await route.continue();return}
   categoryRequest=route.request().postDataJSON().requestId;
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await op.getByRole('dialog',{name:'إضافة تصنيف',exact:true}).getByRole('button',{name:'حفظ',exact:true}).click();
  await categoryEditor.getByText('أعد الحفظ بالمرجع نفسه لتأكيد نتيجة الإنشاء.').waitFor();
  await expect(categoryEditor.getByLabel('الاسم العربي',{exact:true})).toBeDisabled();
  await expect(categoryEditor.getByLabel('الاسم العربي',{exact:true})).toHaveValue('حبوب');
  let retryCategoryRequest;
  await op.route('**/operator/catalogue/categories',async route=>{
   retryCategoryRequest=route.request().postDataJSON().requestId;await route.continue();
  },{times:1});
  try{
   await categoryEditor.locator('button').filter({hasText:'إعادة الحفظ بالمرجع نفسه'}).click({timeout:8000});
  }catch(e){
   console.error('Category retry diagnostics',await op.getByRole('dialog').allTextContents(),await op.getByRole('dialog').getByRole('button').allTextContents(),await op.locator('[role=dialog]').evaluateAll(rows=>rows.map(x=>({title:x.getAttribute('aria-labelledby'),hidden:x.getAttribute('aria-hidden'),display:getComputedStyle(x).display}))));
   throw e;
  }
  try{await op.getByRole('row').filter({hasText:'حبوب'}).waitFor({timeout:8000})}
  catch(e){console.error('Category dialogs',await op.getByRole('dialog').allTextContents());throw e}
  assert.equal(retryCategoryRequest,categoryRequest);
  await op.getByRole('tab',{name:'المنتجات',exact:true}).click();
  await op.getByRole('row').filter({hasText:'أرز الاستيراد'}).getByRole('button',{name:'تصنيف المنتج',exact:true}).click();
  const assign=op.getByRole('dialog').filter({has:op.getByLabel('تصنيف المنتج',{exact:true})});
  await assign.getByLabel('تصنيف المنتج',{exact:true}).click();
  await op.getByText('حبوب',{exact:true}).last().click();
  await op.route('**/operator/catalogue/products/*/category',async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await assign.getByRole('button',{name:'حفظ التصنيف',exact:true}).click();
  await assign.getByRole('button',{name:'التحقق من حالة المنتج',exact:true}).click();
  await op.getByText('تم تأكيد تصنيف المنتج.',{exact:true}).waitFor();
  const chooser=m.waitForEvent('filechooser');
  await m.getByRole('button',{name:'اختيار ملف CSV أو Excel',exact:true}).click();
  await (await chooser).setFiles({name:'offers.csv',mimeType:'text/csv',buffer:Buffer.from(
   'title,unit,priceMinor,currency,stockQty,available,gtin\n'+
   'أرز,كيس,100,YER,4,true,00000000000031\nسكر,كيس,200,YER,5,true,00000000000048\n')});
  await m.getByRole('button',{name:'مراجعة الصفوف',exact:true}).click();
  await m.getByRole('button',{name:'اقتراح التصنيفات',exact:true}).click();
  await m.getByText('تصنيفات مقترحة · حبوب',{exact:true}).waitFor();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await m.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/category-suggestions.png'});
  let barcodeCalls=[],inFlight=0,peak=0,failBarcode=true;
  const barcodeRoute=u=>u.pathname==='/stores/'+storeId+'/shared-catalogue'&&/^000000000000(31|48)$/.test(u.searchParams.get('q')??'');
  await m.route(barcodeRoute,async route=>{
   const code=new URL(route.request().url()).searchParams.get('q');
   barcodeCalls.push(code);inFlight++;peak=Math.max(peak,inFlight);
   try{
    await new Promise(resolve=>setTimeout(resolve,50));
    if(code==='00000000000031'&&failBarcode){failBarcode=false;return await route.fulfill({status:503,json:{error:'unavailable'}})}
    return await route.continue();
   }finally{inFlight--}
  });
  await m.getByRole('button',{name:'مطابقة الباركود تلقائيًا',exact:true}).click();
  await m.getByText('تعذرت مطابقة بعض الباركودات. أعد المحاولة أو ابحث يدويًا.').waitFor();
  assert.equal(peak,2);
  await m.getByRole('button',{name:'مطابقة الباركود تلقائيًا',exact:true}).click();
  await m.getByRole('button',{name:/اعتماد إنشاء 2 عرضًا/}).waitFor();
  assert.deepEqual(barcodeCalls.sort(),['00000000000031','00000000000031','00000000000048']);
  await m.unroute(barcodeRoute);
  await m.getByRole('button',{name:/اعتماد إنشاء 2 عرضًا/}).click();
  let lost;
  await m.route('**/stores/'+storeId+'/catalogue-import/advance',async route=>{
   lost=route.request().postDataJSON();
   const response=await route.fetch();assert.equal(response.status(),200);
   await route.abort('failed');
  },{times:1});
  await m.getByRole('button',{name:'تنفيذ أو استئناف الدفعة',exact:true}).click();
  await m.getByText('لم تتأكد نتيجة الصف الحالي. حدّث الحالة أو أعد الاستئناف بالمرجع نفسه.').waitFor();
  // A new browser context has no access to the previous tab's storage.
  await coverage.finish(m);await m.close();
  m=await login('merchant',merchant,true);
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByText('تم تأكيد 1 من 2 عرضًا.').waitFor();
  let resumed;
  await m.route('**/stores/'+storeId+'/catalogue-import/advance',async route=>{
   resumed=route.request().postDataJSON();await route.continue();
  },{times:1});
  await m.getByRole('button',{name:'تنفيذ أو استئناف الدفعة',exact:true}).click();
  await m.getByText('اكتملت معالجة العروض المعتمدة.').waitFor();
  assert.equal(resumed.requestId,lost.requestId);
  assert.equal(lost.index,0);assert.equal(resumed.index,1);
  const imported=await request(m,'/stores/'+storeId+'/items');
  assert.equal(imported.filter(x=>x.title==='أرز الاستيراد · كيس'&&x.priceMinor===100&&x.stockQty===4).length,1);
  assert.equal(imported.filter(x=>x.title==='سكر الاستيراد · كيس'&&x.priceMinor===200&&x.stockQty===5).length,1);
  await m.getByRole('button',{name:'إغلاق الدفعة',exact:true}).click();
  await m.getByText('تم إغلاق الدفعة.',{exact:true}).waitFor();
  // Restore browser storage for a new import after proving server recovery.
  await coverage.finish(m);await m.close();
  m=await login('merchant',merchant);
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  // Existing offers require explicit opt-in and show the reviewed values.
  const updateChooser=m.waitForEvent('filechooser');
  await m.getByRole('button',{name:'اختيار ملف CSV أو Excel',exact:true}).click();
  await (await updateChooser).setFiles(path.join(__dirname,'fixtures/offers.xlsx'));
  await m.getByRole('button',{name:'Offers',exact:true}).click();
  await m.getByRole('button',{name:'مراجعة الصفوف',exact:true}).click();
  await m.getByRole('button',{name:'مطابقة الباركود تلقائيًا',exact:true}).click();
  const selectUpdates=m.getByRole('button',{name:'تحديد التحديث للاعتماد',exact:true});
  await selectUpdates.nth(1).waitFor();
  await expect(m.getByRole('button',{name:/اعتماد .* بالأسعار والكميات المعروضة/})).toBeDisabled();
  await selectUpdates.nth(0).click();
  await m.getByRole('button',{name:/اعتماد 1 عرضًا بالأسعار والكميات المعروضة/}).click();
  await m.getByRole('button',{name:'تنفيذ أو استئناف الدفعة',exact:true}).click();
  await m.getByText('اكتملت معالجة العروض المعتمدة.').waitFor();
  const updated=await request(m,'/stores/'+storeId+'/items');
  assert.equal(updated.find(x=>x.title==='أرز الاستيراد · كيس').priceMinor,150);
  assert.equal(updated.find(x=>x.title==='أرز الاستيراد · كيس').stockQty,6);
  assert.equal(updated.find(x=>x.title==='سكر الاستيراد · كيس').priceMinor,200);
  await m.getByRole('button',{name:'إغلاق الدفعة',exact:true}).click();
  await m.getByText('تم إغلاق الدفعة.',{exact:true}).waitFor();
  // Explicit fixed packs use the same durable import, while an existing
  // unmeasured offer cannot be converted by an import.
  await coverage.checkpoint(op);await op.reload();await openOperatorSection(op,'كتالوج المنتجات');
  await op.getByRole('button',{name:'إضافة منتج',exact:true}).click();
  await op.getByLabel('اسم المنتج',{exact:true}).fill('عدس عبوات القياس');
  await op.getByLabel('اسم المتغير',{exact:true}).fill('كيس');
  await chooseOperatorCategory(op);
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'عدس عبوات القياس'}).waitFor();
  await op.getByRole('dialog').waitFor({state:'hidden'});
  const packChooser=m.waitForEvent('filechooser');
  await m.getByRole('button',{name:'اختيار ملف CSV أو Excel',exact:true}).click();
  await (await packChooser).setFiles({name:'fixed-packs.csv',mimeType:'text/csv',buffer:Buffer.from(
   'title,unit,priceMinor,currency,stockQty,available,packKind,baseAmount,rateMinor\n'+
   'عدس عبوات القياس,عبوة 250 غ,300,YER,8,true,mass,250,1200\n'+
   'أرز الاستيراد,عبوة 250 غ,300,YER,8,true,mass,250,1200\n')});
  await m.getByRole('button',{name:'مراجعة الصفوف',exact:true}).click();
  await m.getByText(/عبوة ثابتة · 250 غ/).first().waitFor();
  await m.getByRole('button',{name:'اقتراح مطابقات بالأسماء',exact:true}).click();
  await m.getByRole('button',{name:/^عدس عبوات القياس.*كيس/}).click();
  await m.getByRole('button',{name:/^أرز الاستيراد.*كيس/}).click();
  await m.getByText('لا يمكن تحويل عرض موجود إلى عبوة مقاسة عبر الاستيراد. استخدم تعديل العرض أو اختر مطابقة جديدة.').waitFor();
  await m.getByRole('button',{name:/اعتماد إنشاء 1 عرضًا/}).click();
  let packRequest;
  await m.route('**/stores/'+storeId+'/catalogue-import/advance',async route=>{
   packRequest=route.request().postDataJSON();
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await m.getByRole('button',{name:'تنفيذ أو استئناف الدفعة',exact:true}).click();
  await m.getByText('لم تتأكد نتيجة الصف الحالي. حدّث الحالة أو أعد الاستئناف بالمرجع نفسه.').waitFor();
  await coverage.checkpoint(m);await m.reload();await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByText('تم تأكيد 1 من 1 عرضًا.').waitFor();
  assert.equal(packRequest.index,0);
  const packItems=await request(m,'/stores/'+storeId+'/items');
  const pack=packItems.filter(x=>x.title==='عدس عبوات القياس · كيس');
  assert.equal(pack.length,1);
  assert.equal(pack[0].unit,'عبوة 250 غ');assert.equal(pack[0].priceMinor,300);assert.equal(pack[0].stockQty,8);
  const publicPacks=await request(m,'/public/stores/'+storeId+'/items');
  assert.deepEqual(publicPacks.find(x=>x.id===pack[0].id)?.comparisonPrice,{kind:'mass',priceMinor:1200});
  await m.getByRole('button',{name:'إغلاق الدفعة',exact:true}).click();
  await m.getByText('تم إغلاق الدفعة.',{exact:true}).waitFor();
  // A workbook uses the same measured review and durable recovery.
  await op.reload();await openOperatorSection(op,'كتالوج المنتجات');
  await op.getByRole('button',{name:'إضافة منتج',exact:true}).click();
  await op.getByLabel('اسم المنتج',{exact:true}).fill('زيت عبوات القياس');
  await op.getByLabel('اسم المتغير',{exact:true}).fill('زجاجة');
  await chooseOperatorCategory(op);
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'زيت عبوات القياس'}).waitFor();
  await op.getByRole('dialog').waitFor({state:'hidden'});
  const workbookChooser=m.waitForEvent('filechooser');
  await m.getByRole('button',{name:'اختيار ملف CSV أو Excel',exact:true}).click();
  await (await workbookChooser).setFiles(path.join(__dirname,'fixtures/fixed-packs.xlsx'));
  await m.getByRole('button',{name:'مراجعة الصفوف',exact:true}).click();
  await m.getByText(/عبوة ثابتة · 500 مل/).waitFor();
  await m.getByRole('button',{name:'اقتراح مطابقات بالأسماء',exact:true}).click();
  await m.getByRole('button',{name:/^زيت عبوات القياس.*زجاجة/}).click();
  await m.getByRole('button',{name:/اعتماد إنشاء 1 عرضًا/}).click();
  await m.route('**/stores/'+storeId+'/catalogue-import/advance',async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await m.getByRole('button',{name:'تنفيذ أو استئناف الدفعة',exact:true}).click();
  await m.getByText('لم تتأكد نتيجة الصف الحالي. حدّث الحالة أو أعد الاستئناف بالمرجع نفسه.').waitFor();
  await coverage.checkpoint(m);await m.reload();await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByText('تم تأكيد 1 من 1 عرضًا.').waitFor();
  const workbookItems=await request(m,'/stores/'+storeId+'/items');
  const oil=workbookItems.filter(x=>x.title==='زيت عبوات القياس · زجاجة');
  assert.equal(oil.length,1);
  assert.equal(oil[0].unit,'عبوة 500 مل');assert.equal(oil[0].priceMinor,250);assert.equal(oil[0].stockQty,3);
  const publicWorkbook=await request(m,'/public/stores/'+storeId+'/items');
  assert.deepEqual(publicWorkbook.find(x=>x.id===oil[0].id)?.comparisonPrice,{kind:'volume',priceMinor:500});
  await m.getByRole('button',{name:'إغلاق الدفعة',exact:true}).click();
  await m.getByText('تم إغلاق الدفعة.',{exact:true}).waitFor();
  // Name suggestions require a separate selection and update approval.
  const nameChooser=m.waitForEvent('filechooser');
  await m.getByRole('button',{name:'اختيار ملف CSV أو Excel',exact:true}).click();
  await (await nameChooser).setFiles({name:'names.csv',mimeType:'text/csv',buffer:Buffer.from(
   'title,unit,priceMinor,currency,stockQty,available\nأرز الاستيراد,كيس,300,YER,6,true\n')});
  await m.getByRole('button',{name:'مراجعة الصفوف',exact:true}).click();
  await m.getByRole('button',{name:'اقتراح مطابقات بالأسماء',exact:true}).click();
  await m.getByText('اقتراحات الكتالوج · اختر المطابقة بعد المراجعة').waitFor();
  assert.equal(await m.getByRole('button',{name:'تحديد التحديث للاعتماد',exact:true}).count(),0);
  await m.getByRole('button',{name:/أرز الاستيراد.*00000000000031/}).click();
  await m.getByRole('button',{name:'تحديد التحديث للاعتماد',exact:true}).waitFor();
  await expect(m.getByRole('button',{name:/اعتماد .* بالأسعار والكميات المعروضة/})).toBeDisabled();
  await m.getByRole('button',{name:'تعديل مطابقة الأعمدة',exact:true}).click();
  // A custom heading mapping survives a new tab in the same browser profile.
  const mappedCSV=Buffer.from('title,unit,customPrice,currency,stockQty,available\nخبز,حبة,10,YER,2,true\n');
  const pickMapping=async page=>{
   const chooser=page.waitForEvent('filechooser');
   await page.getByRole('button',{name:'اختيار ملف CSV أو Excel',exact:true}).click();
   await (await chooser).setFiles({name:'mapping.csv',mimeType:'text/csv',buffer:mappedCSV});
  }
  await pickMapping(m);
  await m.getByRole('button',{name:/السعر بالوحدة الصغرى · غير محدد/}).click();
  await m.getByRole('button',{name:'customPrice',exact:true}).click();
  await m.getByRole('button',{name:'مراجعة الصفوف',exact:true}).click();
  const firstTab=m;
  m=await login('merchant',merchant,false,firstTab.context());
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await pickMapping(m);
  await m.getByRole('button',{name:/السعر بالوحدة الصغرى · customPrice/}).waitFor();
  await expect(m.getByRole('button',{name:'مراجعة الصفوف',exact:true})).toBeEnabled();
  await m.getByRole('button',{name:'استعادة المطابقة التلقائية',exact:true}).click();
  await m.getByRole('button',{name:/السعر بالوحدة الصغرى · غير محدد/}).waitFor();
  await expect(m.getByRole('button',{name:'مراجعة الصفوف',exact:true})).toBeDisabled();
  console.log('Shared catalogue browser journey passed');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
main().catch(e=>{console.error(e);process.exitCode=1});
