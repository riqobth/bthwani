const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');

async function verify(){
 const [url,[email,password],storeId,paidId,freeId,packId]=JSON.parse(readFileSync(0,'utf8'));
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
  await coverage.start(page,'customer',url);
  stage='open direct store';
  await page.goto(url+'/?shop='+storeId);
  stage='sign in';
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByText('دخول',{exact:true}).click();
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
  const freeOrder=await freeResult.json();assert.equal(freeOrder.totalMinor,0);assert.equal(freeOrder.paymentStatus,'not_required');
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
  await page.goto(url+'/?shop='+storeId);
  await free.getByText('0 YER / piece · المتاح 5',{exact:true}).waitFor();
  await add(free).click();
  stage='select mixed offers';
  await add(paid).click();
  await page.getByText('الإجمالي 150 YER',{exact:true}).waitFor();
  assert.ok(await confirm.isEnabled());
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
   await page.goto(url+'/?shop='+storeId);
   const pack=page.getByTestId('market-offer-'+packId);
   await pack.getByText('300 YER / عبوة 250 غ · المتاح 8',{exact:true}).waitFor();
   for(let n=0;n<3;n++)await add(pack).click();
   await page.getByText('الإجمالي 900 YER',{exact:true}).waitFor();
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
   console.log('PASS actual Customer buys three fixed 250 g packs at exact price and releases all three on cancellation');
  }
 }catch(e){throw new Error(stage+': '+e.message.split('\n')[0],{cause:e});}
 finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error('Customer price browser',e.name,e.message.split('\n')[0]);process.exitCode=1});
