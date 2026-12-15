const { BrowserCoverage } = require('../_shared/browser-coverage.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
let stage='login';
async function verify(){
 const [url,email,password,storeName,storeId,unitHistoryId,captainId]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const coverage = new BrowserCoverage();
 const browser=await launchBrowser();
 try{
  const context=await browser.newContext({viewport:{width:430,height:850}});
  const page=await context.newPage();
  await coverage.start(page, 'merchant', url);
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const select=()=>page.getByText(storeName,{exact:true}).first().click();
  await select();
  const itemsURL=url+'/stores/'+storeId+'/items';
  const title='Synthetic catalogue attempt '+Date.now();
  stage='private input';
  await page.getByLabel('اسم المنتج',{exact:true}).fill(title);
  await page.getByLabel('الوحدة',{exact:true}).fill('piece');
  await page.getByLabel('السعر بالوحدة الصغرى').fill('');
  await page.getByLabel('الكمية المتوفرة').fill('٠');
  assert.ok(await page.getByRole('button',{name:'إضافة منتج',exact:true}).isDisabled());
  await page.getByLabel('السعر بالوحدة الصغرى').fill('٠');
  await page.getByLabel('الكمية المتوفرة').fill('');
  assert.ok(await page.getByRole('button',{name:'إضافة منتج',exact:true}).isDisabled());
  await page.getByLabel('الكمية المتوفرة').fill('٠');
  let original,committed;
  const requests=[];
  await page.route(itemsURL,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   const body=route.request().postDataJSON();
   requests.push(body);
   const result=await route.fetch({maxRedirects:0});
   assert.equal(result.status(),200);
   const saved=await result.json();
   if(original){
    assert.deepEqual(body,original);
    assert.equal(saved.id,committed.id);
    return route.fulfill({response:result});
   }
   original=body;committed=saved;
   assert.equal(body.stockQty,0);assert.equal(body.priceMinor,0);assert.equal(saved.priceMinor,0);
   await route.abort();
  });
  stage='private lost reply';
  await page.getByRole('button',{name:'إضافة منتج',exact:true}).click();
  await page.getByRole('button',{name:'إعادة تأكيد إضافة المنتج',exact:true}).waitFor();
  await page.getByText('لم تتأكد نتيجة إضافة المنتج.',{exact:false}).waitFor();
  async function resumeStore(){
   const restored=page.waitForResponse(r=>r.url()===url+'/stores'&&r.request().method()==='GET'&&r.status()===200);
   await page.evaluate(()=>window.dispatchEvent(new Event('focus')));
   await restored;
   await select();
  }
  stage='private remount';
  await resumeStore();
  assert.equal(await page.getByLabel('اسم المنتج',{exact:true}).inputValue(),title);
  assert.equal(await page.getByLabel('الكمية المتوفرة').inputValue(),'0');
  assert.equal(await page.getByLabel('السعر بالوحدة الصغرى').inputValue(),'0');
  stage='private replay';
  const createdRow=page.getByTestId('catalog-offer-'+committed.id);
  await createdRow.first().waitFor();
  console.log('Catalogue row count before replay',await createdRow.count());
  assert.equal(await createdRow.count(),1,'one rendered row after remount');
  await page.getByRole('button',{name:'إعادة تأكيد إضافة المنتج',exact:true}).click();
  await page.getByText('تمت إضافة المنتج.',{exact:true}).waitFor();
  assert.equal(requests.length,2);
  console.log('Catalogue row count after replay',await createdRow.count());
  assert.equal(await createdRow.count(),1,'one rendered row after confirmed replay');
  assert.deepEqual(requests[0],requests[1]);
  const list=await context.request.get(itemsURL);
  assert.equal(list.status(),200);
  const rows=await list.json();
  assert.equal(rows.filter(x=>x.title===title).length,1);
  assert.equal(rows.find(x=>x.title===title).id,committed.id);
  const originalReceipt=await context.request.get(url+'/stores/'+storeId+'/item-creations/'+original.requestId);
  assert.equal(originalReceipt.status(),200);
  assert.deepEqual(await originalReceipt.json(),{storeId,itemId:committed.id,...original});

  const sharedURL=itemsURL+'/'+committed.id+'/shared-offers';
  let sharedBody,sharedReceipt;
  const sharedRequests=[];
  await page.route(sharedURL,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   const body=route.request().postDataJSON();
   sharedRequests.push(body);
   const response=await route.fetch({maxRedirects:0});
   assert.equal(response.status(),200);
   const receipt=await response.json();
   if(sharedBody){
    assert.deepEqual(body,sharedBody);
    assert.deepEqual(receipt,sharedReceipt);
    return route.fulfill({response});
   }
   sharedBody=body;sharedReceipt=receipt;
   assert.equal(body.priceMinor,0);assert.equal(receipt.priceMinor,0);
   await route.abort();
  });
  stage='shared input';
  await createdRow.getByRole('button',{name:'إنشاء عرض مشترك — '+title,exact:true}).click();
  await page.getByLabel('سعر العرض المشترك').fill('');
  assert.ok(await page.getByRole('button',{name:'حفظ العرض المشترك',exact:true}).isDisabled());
  await page.getByLabel('سعر العرض المشترك').fill('٠');
  stage='shared lost reply';
  await page.getByRole('button',{name:'حفظ العرض المشترك',exact:true}).click();
  await page.getByRole('button',{name:'إعادة تأكيد العرض نفسه',exact:true}).waitFor();
  stage='shared remount';
  await resumeStore();
  assert.equal(await page.getByLabel('سعر العرض المشترك').inputValue(),'0');
  stage='shared replay';
  await page.getByRole('button',{name:'إعادة تأكيد العرض نفسه',exact:true}).click();
  await page.getByText('تم إنشاء العرض المشترك دون إضافة مخزون.',{exact:true}).waitFor();
  assert.equal(sharedRequests.length,2);
  assert.deepEqual(sharedRequests[0],sharedRequests[1]);
  const source=await context.request.get(itemsURL+'/'+committed.id+'/stock');
  const alias=await context.request.get(itemsURL+'/'+sharedReceipt.itemId+'/stock');
  assert.equal(source.status(),200);assert.equal(alias.status(),200);
  const s=await source.json(),a=await alias.json();
  assert.equal(s.stockId,a.stockId);assert.equal(s.availableQty,0);assert.equal(a.availableQty,0);
  console.log('PASS actual Merchant private and shared creation lost-reply replay across session-screen remount');
  stage='historical units';
  const historyRow=page.getByTestId('catalog-offer-'+unitHistoryId);
  await historyRow.getByRole('button',{name:'عرض المخزون — Explicit unit recount fixture',exact:true}).click();
  const text='جرد بوحدة جديدة · السابق: 7 piece · الحالي: 2 box';
  await historyRow.getByText(text,{exact:true}).waitFor();
  const refresh=page.waitForResponse(r=>r.url()===itemsURL+'/'+unitHistoryId+'/stock'&&r.request().method()==='GET');
  await historyRow.getByRole('button',{name:'تحديث تفاصيل المخزون',exact:true}).click();
  const refreshed=await refresh;
  assert.equal(refreshed.status(),200);
  const refreshedStock=await refreshed.json();
  assert.ok(refreshedStock.recentMovements.some(m=>m.kind==='unit_recount'&&m.previousUnit==='piece'&&m.availableBefore===7&&m.unit==='box'&&m.availableAfter===2));
  await historyRow.getByText(text,{exact:true}).waitFor();
  await historyRow.getByRole('button',{name:'إغلاق تفاصيل المخزون',exact:true}).click();
  await historyRow.getByText(text,{exact:true}).waitFor({state:'detached'});
  console.log('PASS actual Merchant stock history preserves both historical units on readback and refresh');
  if(captainId!==undefined){
   stage='exact captain membership';
   const writes=[];
   const target='/stores/'+storeId+'/captains/'+captainId;
   page.on('request',request=>{
    const pathname=new URL(request.url()).pathname;
    if(request.method()==='PUT'&&pathname.startsWith('/stores/'+storeId+'/captains/'))writes.push({pathname,body:request.postDataJSON()});
   });
   const input=page.getByLabel('رقم الكابتن',{exact:true});
   const add=page.getByRole('button',{name:'إضافة كابتن للمتجر',exact:true});
   for(const invalid of [String(captainId)+'.0','0','2e1','0x14','9007199254740992']){
    await input.fill(invalid);
    await add.click();
    await page.getByText('أدخل رقم كابتن صحيحًا.',{exact:true}).waitFor();
    assert.equal(await input.inputValue(),invalid);
    assert.deepEqual(writes,[]);
   }
   const saved=page.waitForResponse(r=>r.url()===url+target&&r.request().method()==='PUT');
   await input.fill(String(captainId).replace(/[0-9]/g,d=>String.fromCharCode(0x660+Number(d))));
   await add.click();
   const response=await saved;
   assert.equal(response.status(),200);
   assert.deepEqual(await response.json(),{personId:captainId,active:true,captainActive:true});
   await page.getByText('كابتن رقم '+captainId+' — نشط على المتجر',{exact:true}).waitFor();
   assert.deepEqual(writes,[{pathname:target,body:{active:true}}]);
   console.log('PASS actual Merchant rejects nonexact captain identifiers and links the exact Arabic ID');
  }

 }finally{try { await coverage.finishAll(); } finally { await browser.close(); }}
}
verify().catch(e=>{console.error('Catalogue browser',stage,e.name,e.message.split('\n')[0]);process.exitCode=1});
