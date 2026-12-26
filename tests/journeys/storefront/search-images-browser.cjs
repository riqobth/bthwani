// Read-only synthetic Store search. All catalogue and image responses are intercepted.
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const origin='http://customer.localhost:'+(process.env.BTHWANI_PREVIEW_PORT||'60279');
const store={id:789,categoryId:null,name:'متجر رحلة البحث',city:'صنعاء',address:'شارع الاختبار',activity:'بقالة',
 acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:false,scheduleEnabled:false,
 openNow:true,timeZone:'Asia/Aden',weeklyHours:Array.from({length:7},()=>[])};
const offers=Array.from({length:49},(_,i)=>({id:900+i,storeId:789,title:'تمر '+(i+1),
 priceMinor:450,currency:'YER',unit:'علبة',stockQty:5}));
const pixel=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=','base64');
async function run(){
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  let batches=[];
  await page.route(/\/public\/stores\/789\/item-images(?:\?|$)/,route=>{
   const ids=new URL(route.request().url()).searchParams.get('itemIds').split(',').map(Number);
   batches.push(ids);
   assert.ok(ids.length<=24);
   return route.fulfill({json:ids.map(itemId=>({itemId,digest:'a'.repeat(64)}))});
  });
  await page.route(/\/public\/stores\/789\/items\/\d+\/images\//,route=>
   route.fulfill({contentType:'image/png',body:pixel}));
  await page.route(/\/public\/stores\/789\/items(?:\?|$)/,route=>{
   const params=new URL(route.request().url()).searchParams;
   return route.fulfill({json:params.has('q')?offers:offers.filter(item=>item.id>Number(params.get('afterId')||0)).slice(0,24)});
  });
  await page.route(/\/public\/stores\/789(?:\?|$)/,route=>route.fulfill({json:store}));
  await page.goto(origin+'/store/789');
  await page.getByRole('button',{name:'البحث في المنتجات'}).click();
  await page.getByLabel('عبارة بحث منتجات المتجر').fill('تمر');
  const dialog=page.getByTestId('store-product-search');
  await dialog.getByRole('button',{name:'عرض تمر 1',exact:true}).waitFor();
  await page.waitForFunction(()=>Array.from(document.querySelectorAll('[data-testid="store-product-search"] img'))
   .some(i=>i.complete&&i.naturalWidth>0));
  await dialog.getByRole('button',{name:'عرض المزيد من النتائج'}).click();
  await dialog.getByRole('button',{name:'عرض تمر 25',exact:true}).waitFor();
  await dialog.getByRole('button',{name:'عرض المزيد من النتائج'}).click();
  await dialog.getByRole('button',{name:'عرض تمر 49',exact:true}).waitFor();
  await page.waitForFunction(()=>Array.from(document.querySelectorAll('[data-testid="store-product-search"] img')).length>=49);
  assert.ok(batches.some(ids=>ids.includes(948)));
  await dialog.getByRole('button',{name:'عرض تمر 49',exact:true}).click();
  await page.getByRole('button',{name:'العودة إلى البحث'}).click();
  assert.equal(await page.getByLabel('عبارة بحث منتجات المتجر').inputValue(),'تمر');
  console.log('PASS Store search thumbnails, bounded image batches, paging and return');
 }finally{await browser.close()}
}
run().catch(error=>{console.error(error.stack||error);process.exitCode=1});
