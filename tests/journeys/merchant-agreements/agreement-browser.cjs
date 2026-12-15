const { BrowserCoverage } = require('../_shared/browser-coverage.cjs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { readFileSync } = require('node:fs');
const assert = require('node:assert/strict');

let stage='login';
async function verify(){
 const [url,email,password,storeName,versionId,stockItemId,stockTitle]=JSON.parse(readFileSync(0,'utf8'));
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
  await page.getByText(storeName,{exact:true}).first().click();
  if(stockItemId){
  stage='read stock';
   const path='/items/'+stockItemId+'/stock';
   const read=page.waitForResponse(r=>new URL(r.url()).pathname.endsWith(path)&&r.request().method()==='GET');
   await page.getByRole('button',{name:'عرض المخزون — '+stockTitle,exact:true}).click();
   const response=await read;assert.equal(response.status(),200);
   const detail=await response.json();assert.equal(detail.itemId,stockItemId);
   await page.getByText('المتاح: '+detail.availableQty+' · المحجوز: '+detail.heldQty+' · '+detail.unit,{exact:true}).waitFor();
   await page.getByText('أحدث حركات المخزون',{exact:true}).waitFor();
  stage='close stock';
   const heading=page.getByText('الكتالوج والأسعار',{exact:true});
   const row=page.getByTestId('catalog-offer-'+stockItemId);
   const panel=page.getByText('أحدث حركات المخزون',{exact:true});
   for(let cycle=0;cycle<3;cycle++){
    if(cycle>0){
     await row.getByRole('button',{name:'عرض المخزون — '+stockTitle,exact:true}).click();
     await panel.waitFor();
    }
    assert.equal(await heading.count(),1,'one catalogue before close');
    assert.equal(await row.count(),1,'one stock offer before close');
    await page.getByRole('button',{name:'إغلاق تفاصيل المخزون',exact:true}).click();
    await panel.waitFor({state:'detached'});
    assert.equal(await heading.count(),1,'one catalogue after close');
    assert.equal(await row.count(),1,'one stock offer after close');
   }
  stage='open shared form';
   const create=page.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/items/'+stockItemId+'/shared-offers')&&r.request().method()==='POST');
   await page.getByRole('button',{name:'إنشاء عرض مشترك — '+stockTitle,exact:true}).click();
  stage='enter price';
   await page.getByLabel('سعر العرض المشترك').fill('345');
  stage='submit shared offer';
   await page.getByRole('button',{name:'حفظ العرض المشترك',exact:true}).click();
  stage='read receipt';
   const saved=await create;assert.equal(saved.status(),200,'shared offer POST HTTP status');
   const receipt=await saved.json();
   assert.equal(receipt.available,false,'initial availability');assert.equal(receipt.sourceItemId,stockItemId,'source association');assert.equal(receipt.priceMinor,345,'submitted price');
  stage='wait for confirmation';
   await page.getByText('تم إنشاء العرض المشترك دون إضافة مخزون.',{exact:true}).waitFor();
  stage='catalogue readback';
   const list=await page.request.get(new URL(saved.url()).origin+new URL(saved.url()).pathname.split('/items/')[0]+'/items');
   assert.equal(list.status(),200,'scoped list readback');
   const offer=(await list.json()).find(x=>x.id===receipt.itemId);
   assert.ok(offer,'created offer in list');assert.equal(offer.available,false,'created offer availability');assert.equal(offer.stockQty,detail.availableQty,'unchanged stock');
  stage='stock identity readback';
   const linked=await page.request.get(new URL(saved.url()).origin+new URL(saved.url()).pathname.split('/items/')[0]+'/items/'+receipt.itemId+'/stock');
   assert.equal(linked.status(),200,'linked offer stock readback');assert.equal((await linked.json()).stockId,detail.stockId,'same stock identity');

  }

  stage='agreement';
  await page.getByRole('button',{name:'عرض الاتفاقيات',exact:true}).click();
  await page.getByText('النسخة: '+versionId,{exact:true}).waitFor();
  await page.getByText('العمولة: 4.00% من إجمالي الطلب — YER',{exact:true}).waitFor();
  await page.getByRole('button',{name:'الموافقة على هذه النسخة',exact:true}).click();
  await page.getByText('تأكيد الموافقة على هذه النسخة التجريبية بالضبط.',{exact:true}).waitFor();
  const requests=[];
  page.on('request',r=>{if(r.method()==='POST'&&new URL(r.url()).pathname.endsWith('/consent'))requests.push(new URL(r.url()).pathname);});
  await page.getByRole('button',{name:'تأكيد الموافقة التجريبية',exact:true}).click();
  await page.getByText('تم تسجيل الموافقة · لم تراجع · غير مفعلة',{exact:true}).waitFor();
  assert.equal(requests.length,1);
  assert.ok(requests[0].endsWith('/'+versionId+'/consent'));
  await page.reload();
  await page.getByText(storeName,{exact:true}).first().click();
  await page.getByRole('button',{name:'عرض الاتفاقيات',exact:true}).click();
  await page.getByText('تم تسجيل الموافقة · لم تراجع · غير مفعلة',{exact:true}).waitFor();
  console.log('PASS Merchant agreement consent confirmation and durable readback without activation');
 }finally{try { await coverage.finishAll(); } finally { await browser.close(); }}
}
verify().catch(error=>{console.error(stage,error.name,error.message.split('\n')[0],typeof error.actual==='number'||typeof error.actual==='boolean'?String(error.actual):'',typeof error.expected==='number'||typeof error.expected==='boolean'?String(error.expected):'');process.exitCode=1});
