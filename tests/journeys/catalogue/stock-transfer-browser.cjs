const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [url,email,password,storeName,storeId,itemId,branchName]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  const coverage=new BrowserCoverage();
  await coverage.start(page,'merchant',url);
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await openMerchantSection(page,'المنتجات والمخزون',storeName);
  const row=page.getByTestId('catalog-offer-'+itemId);
  await row.getByRole('button',{name:'عرض المخزون — خبز بر',exact:true}).click();
  const path='/stores/'+storeId+'/items/'+itemId+'/stock/locations';
  const matchPath=u=>u.pathname===path;
  await page.route(matchPath,async route=>{
   if(route.request().method()!=='GET')return route.continue();
   const response=await route.fetch(),data=await response.json();
   assert.equal(data.lastTransfer,null);
   data.stockId='ae66ac00-9b97-417e-8b33-7b07b0f42976';
   await route.fulfill({response,json:data});
  });
  await row.getByRole('button',{name:'عرض أرصدة المواقع',exact:true}).click();
  await row.getByText('تغيّرت هوية المخزون. حدّث تفاصيل المخزون قبل النقل.',{exact:true}).waitFor();
  assert.equal(await row.getByRole('button',{name:'نقل إلى الفرع',exact:true}).count(),0);
  await page.unroute(matchPath);
  await row.getByRole('button',{name:'إعادة تحميل تفاصيل المخزون',exact:true}).click();
  await row.getByRole('button',{name:'عرض أرصدة المواقع',exact:true}).click();
  await row.getByText('المتاح للشراء الآن: 8 رغيف',{exact:true}).waitFor();
  await row.getByRole('button',{name:branchName+' · 0 رغيف',exact:true}).click();
  await row.getByLabel('كمية نقل المخزون').fill('٣');
  let committed,attempt;
  await page.evaluate(()=>{
   const original=Storage.prototype.setItem;
   Storage.prototype.setItem=function(key,value){
    if(key.startsWith('bthwani.merchant.stock-transfer.v1.')){
     Storage.prototype.setItem=original;
     throw new DOMException('Test: tab storage cannot save', 'QuotaExceededError');
    }
    return original.call(this,key,value);
   };
  });
  await page.route(matchPath,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   attempt=route.request().postDataJSON();
   const response=await route.fetch();
   assert.equal(response.status(),200);
   committed=await response.json();
   await route.abort();
  });
  await row.getByRole('button',{name:'نقل إلى الفرع',exact:true}).click();
  assert.equal(attempt,undefined);
  await row.getByRole('button',{name:'تأكيد نقل المخزون',exact:true}).click();
  await row.getByText('لم يُرسل النقل لأن التطبيق لم يتمكن من حفظ مرجع الاسترجاع.',{exact:true}).waitFor();
  assert.equal(attempt,undefined);
  await row.getByRole('button',{name:'نقل إلى الفرع',exact:true}).click();
  await row.getByRole('button',{name:'تأكيد نقل المخزون',exact:true}).click();
  await row.getByRole('status').filter({hasText:'النتيجة غير مؤكدة'}).waitFor();
  assert.equal(committed.branchAvailableAfter,3);
  assert.equal(committed.availableAfter,5);
  await page.unroute(matchPath);
  let replayCount=0;
  page.on('request',r=>{if(r.method()==='POST'&&matchPath(new URL(r.url())))replayCount++});
  const inspect=row.getByRole('button',{name:'عرض المخزون — خبز بر',exact:true});
  const reconcile=row.getByRole('button',{name:'إعادة التحقق من النقل',exact:true});
  await row.getByRole('button',{name:'إغلاق تفاصيل المخزون',exact:true}).click();
  await inspect.click();
  await reconcile.waitFor();
  // Focusing the app remounts sensitive workspace data and revalidates identity.
  await page.evaluate(()=>window.dispatchEvent(new Event('focus')));
  await openMerchantSection(page,'المنتجات والمخزون',storeName);
  await inspect.click();
  await reconcile.waitFor();
  await coverage.checkpoint(page);await page.reload();
  await openMerchantSection(page,'المنتجات والمخزون',storeName);
  await inspect.click();
  await reconcile.waitFor();
  assert.equal(replayCount,0,'reopening, focusing or reloading must not repeat the command');
  assert.equal(await row.getByRole('button',{name:'تأكيد نقل المخزون',exact:true}).count(),0);
  const replay=page.waitForResponse(r=>new URL(r.url()).pathname===path&&r.request().method()==='POST');
  await reconcile.click();
  const response=await replay;
  assert.deepEqual(response.request().postDataJSON(),attempt);
  assert.deepEqual(await response.json(),committed);
  assert.equal(replayCount,1);
  assert.equal(await page.evaluate(()=>Object.keys(sessionStorage).some(key=>key.startsWith('bthwani.merchant.stock-transfer.v1.'))),false);
  await row.getByText('المتاح للشراء الآن: 5 رغيف',{exact:true}).waitFor();
  await row.getByRole('button',{name:branchName+' · 3 رغيف',exact:true}).waitFor();
  await row.getByText('صادر في نقل · 8 ← 5 رغيف',{exact:true}).waitFor();
  await coverage.finish(page);
  console.log('PASS Merchant restores an exact pending transfer across panel close, focus and full tab reload without automatic replay');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error('Stock transfer browser:',e.stack.split('\n').filter(l=>l.includes('stock-transfer-browser.cjs:')).join('\n'));process.exitCode=1});
