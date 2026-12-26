const assert=require('node:assert/strict');
const {expect}=require('playwright/test');
const {launchBrowser}=require('../_shared/browser-launch.cjs');

const origin='http://customer.localhost:'+(process.env.BTHWANI_PREVIEW_PORT||'60279');
const store={id:789,categoryId:null,name:'متجر رحلة البحث',city:'صنعاء',address:'شارع الاختبار',activity:'بقالة',
 acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:false,scheduleEnabled:false,
 openNow:true,timeZone:'Asia/Aden',weeklyHours:Array.from({length:7},()=>[])};
const offer={id:903,storeId:store.id,title:'تمر رحلة البحث',priceMinor:450,currency:'YER',unit:'علبة',stockQty:5};

async function verify(){
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  let accountReads=0;
  await page.route('**/me',route=>route.fulfill({status:++accountReads===1?503:401,json:{code:'unavailable'}}));
  await page.route(/\/public\/stores(?:\/789(?:\/items)?)?\?/,route=>{
   const path=new URL(route.request().url()).pathname;
   return route.fulfill({json:path.endsWith('/items')?[offer]:path.endsWith('/789')?store:[store]});
  });
  await page.route('**/public/stores/789/item-images?*',route=>{
   const ids=new URL(route.request().url()).searchParams.get('itemIds').split(',').map(Number);
   assert.ok(ids.includes(offer.id));
   return route.fulfill({json:[{itemId:offer.id,digest:'a'.repeat(64)}]});
  });
  await page.route('**/public/stores/789/items/903/images/*',route=>route.fulfill({
   contentType:'image/png',body:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=','base64'),
  }));
  let releaseOld;
  const oldResponse=new Promise(resolve=>{releaseOld=resolve});
  let attempts=0;
  let nextAttempts=0;
  await page.route('**/public/marketplace-offers?*',async route=>{
   const query=new URL(route.request().url()).searchParams.get('q');
   if(query==='بحث بطيء'){
    await oldResponse;
    return route.fulfill({json:[{...offer,id:904,title:'نتيجة البحث القديم'}]});
   }
   if(++attempts===1)return route.fulfill({status:503,json:{code:'unavailable'}});
   if(Number(new URL(route.request().url()).searchParams.get('offset'))>0){
    if(++nextAttempts===1)return route.fulfill({status:503,json:{code:'unavailable'}});
    return route.fulfill({json:[]});
   }
   return route.fulfill({json:[offer,...Array.from({length:23},(_,i)=>({...offer,id:905+i,title:`تمر إضافي ${i+1}`}))]});
  });
  await page.goto(origin);
  await expect(page.getByRole('button',{name:'إعادة المحاولة الآن',exact:true})).toBeVisible();
  await page.getByRole('button',{name:'إعادة المحاولة الآن',exact:true}).click();
  await expect(page.getByRole('button',{name:'إعادة المحاولة الآن',exact:true})).toHaveCount(0);
  assert.ok(accountReads>=2,'manual retry must reread the account');
  const storeCard=page.getByTestId('market-store-'+store.id);
  await expect(storeCard.getByText(store.name,{exact:true})).toBeVisible();
  assert.equal(await storeCard.locator('img').count(),0,'a category illustration must not stand in for a Store logo');
  await page.goto(origin+'/?browse=1&search=1');
  await page.getByRole('tab',{name:'المنتجات',exact:true}).click();
  const field=page.getByLabel('البحث عن منتج في جميع المتاجر',{exact:true});
  const submit=page.getByRole('button',{name:'بحث في كل المتاجر',exact:true});
  await field.fill('بحث بطيء');
  const pending=page.waitForRequest(request=>request.url().includes('/public/marketplace-offers?'));
  await submit.click();
  const oldRequest=await pending;
  await field.fill('تمر');
  try{await expect(submit).toBeEnabled({timeout:3000})}finally{releaseOld()}
  await (await oldRequest.response())?.finished();
  await expect(page.getByText('نتيجة البحث القديم',{exact:true})).toHaveCount(0);
  await submit.click();
  await expect(page.getByRole('alert').filter({hasText:'تعذّر البحث عن المنتجات'})).toBeVisible();
  await submit.click();
  await expect(page.getByText(offer.title,{exact:true})).toBeVisible();
  await expect(page.getByRole('img',{name:offer.title,exact:true})).toBeVisible();
  await page.getByRole('button',{name:'النتائج التالية',exact:true}).click();
  await expect(page.getByRole('alert').filter({hasText:'تعذّر البحث عن المنتجات'})).toBeVisible();
  await expect(page.getByText(offer.title,{exact:true})).toBeVisible();
  await page.getByRole('button',{name:'إعادة محاولة الصفحة',exact:true}).click();
  await expect(page.getByRole('button',{name:'النتائج السابقة',exact:true})).toBeVisible();
  await page.getByRole('button',{name:'النتائج السابقة',exact:true}).click();
  await expect(page.getByText(offer.title,{exact:true})).toBeVisible();
  await field.fill('');
  await expect(page.getByText(offer.title,{exact:true})).toHaveCount(0);
  await field.fill('تمر');
  await submit.click();
  await page.getByRole('button',{name:'عرض تفاصيل '+offer.title,exact:true}).click();
  await page.waitForURL(url=>url.pathname===`/store/${store.id}`&&url.searchParams.get('item')===String(offer.id));
  await expect(page.getByRole('button',{name:'إغلاق التفاصيل',exact:true})).toBeVisible();
  await expect(page.getByTestId('store-product-option-'+offer.id).getByRole('button',{name:'إضافة للسلة',exact:true})).toBeEnabled();
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
  await page.getByRole('button',{name:'إغلاق التفاصيل',exact:true}).click();
  await page.getByRole('button',{name:'العودة إلى نتائج المنتجات',exact:true}).click();
  await expect(field).toHaveValue('تمر');
  await expect(page.getByText(offer.title,{exact:true})).toBeVisible();
  await page.getByRole('button',{name:'عرض تفاصيل '+offer.title,exact:true}).click();
  await page.waitForURL(url=>url.pathname===`/store/${store.id}`);
  await page.goBack();
  await expect(field).toHaveValue('تمر');
  await expect(page.getByText(offer.title,{exact:true})).toBeVisible();
  await page.goto(`${origin}/store/${store.id}?item=${offer.id}&from=product-search`);
  await expect(page.getByRole('button',{name:'إغلاق التفاصيل',exact:true})).toBeVisible();
  await page.getByRole('button',{name:'إغلاق التفاصيل',exact:true}).click();
  await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
  await page.waitForURL(origin+'/');
  console.log('PASS marketplace search ignores superseded replies, retries, pages back, opens exact product details and preserves results on return');
 }finally{await browser.close()}
}
// The live mode expects marketplace_text_search.sql in an owned synthetic profile.
async function verifyLive(){
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  const stores=await page.request.get(`${origin}/public/stores`);
  assert.equal(stores.status(),200);
  const published=await stores.json();
  const target=published.find(store=>store.name==='متجر البحث النصي 101');
  assert.ok(target&&published.filter(store=>store.id<target.id).length>=100);
  await page.goto(origin+'/?browse=1&search=1');
  await page.getByRole('tab',{name:'المنتجات',exact:true}).click();
  await page.getByLabel('البحث عن منتج في جميع المتاجر',{exact:true}).fill('ارز تجربة البحث النصي');
  const result=page.waitForResponse(response=>new URL(response.url()).pathname==='/public/marketplace-offers');
  await page.getByRole('button',{name:'بحث في كل المتاجر',exact:true}).click();
  const response=await result;
  assert.equal(response.status(),200);
  const [item,...others]=await response.json();
  assert.equal(others.length,0);
  assert.equal(item.storeId,target.id);
  await expect(page.getByText(`${target.name} · ${item.unit}`,{exact:true})).toBeVisible();
  await page.getByRole('button',{name:'عرض تفاصيل '+item.title,exact:true}).click();
  await expect(page.getByLabel('إضافة '+item.title+' من التفاصيل',{exact:true})).toBeVisible();
  await page.goBack();
  await expect(page.getByText(`${target.name} · ${item.unit}`,{exact:true})).toBeVisible();
  assert.equal(new URL(page.url()).searchParams.get('browse'),'1');
  const scoped=await page.request.get(`${origin}/public/stores/${target.id}/items`,{params:{q:'ارز'}});
  assert.equal(scoped.status(),200);
  assert.deepEqual((await scoped.json()).map(row=>row.id),[item.id]);
  console.log('PASS real Customer, HTTP and PostgreSQL marketplace search beyond 100 Stores and exact direct item read');
 }finally{await browser.close()}
}

(process.argv.includes('--live')?verifyLive():verify()).catch(error=>{console.error(error.stack);process.exitCode=1});
