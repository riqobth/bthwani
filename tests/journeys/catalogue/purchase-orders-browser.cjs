const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [origin,email,password,storeName,itemId,itemName,branchName]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  if(/^http:\/\/127\.0\.0\.1:[0-9]+$/.test(origin))await serveFixtureRole(page,origin,'merchant');
  await coverage.start(page,'merchant',origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const inspect=async()=>{
   await openMerchantSection(page,'المنتجات والمخزون',storeName);
   if(!itemId){
    const button=page.getByRole('button',{name:/^عرض المخزون — /}).first();
    await button.waitFor();
    await button.click();
    return page.getByTestId('purchase-orders').first();
   }
   const row=page.getByTestId('catalog-offer-'+itemId);
   await row.getByRole('button',{name:'عرض المخزون — '+itemName,exact:true}).click();
   return row.getByTestId('purchase-orders');
  }
  let panel=await inspect();
  const supplier='مورد اختبار '+Date.now();
  await panel.getByRole('button',{name:'عرض الموردين',exact:true}).click();
  await panel.getByLabel('اسم المورد الجديد').fill(supplier);
  await panel.getByRole('button',{name:'مراجعة إضافة المورد',exact:true}).click();
  await panel.getByRole('button',{name:'تأكيد المورد',exact:true}).click();
  await panel.getByText('تم تحديث الموردين.',{exact:true}).waitFor();
  await panel.getByRole('button',{name:supplier,exact:true}).click();
  await panel.getByLabel('الكمية').fill('٣');
  await panel.getByRole('button',{name:'مراجعة أمر الشراء',exact:true}).click();
  await panel.getByRole('button',{name:'تأكيد',exact:true}).click();
  await panel.getByText('سُجّل أمر الشراء.',{exact:true}).waitFor();
  const order=panel.getByText(new RegExp('^'+supplier+' · استُلم'));
  await order.waitFor();
  await order.locator('..').getByRole('button',{name:'استلام من هذا الأمر',exact:true}).click();
  await panel.getByLabel('الكمية').fill('١');
  const deliveryReference='purchase-browser-'+Date.now();
  await panel.getByLabel('مرجع التسليم').fill(deliveryReference);
  if(branchName){
   await panel.getByRole('button',{name:'عرض مواقع الاستلام',exact:true}).click();
   await panel.getByRole('button',{name:branchName,exact:true}).click();
  }
  await panel.getByRole('button',{name:'تسجيل دفعة وصلاحية اختياري',exact:true}).click();
  await panel.getByLabel('رمز الدفعة').fill('LOT-BROWSER');
  await panel.getByLabel('تاريخ الصلاحية').fill('2090-12-31');
  const path=/\/purchase-orders\/[^/]+\/lot-receipts$/;
  let input,receipt;
  await page.route(path,async route=>{
   input=route.request().postDataJSON();
   const response=await route.fetch();
   assert.equal(response.status(),200);
   receipt=await response.json();
   await route.abort();
  });
  await panel.getByRole('button',{name:'مراجعة الاستلام',exact:true}).click();
  await panel.getByRole('button',{name:'تأكيد',exact:true}).click();
  await panel.getByText('تعذر تأكيد النتيجة. أعد التحقق من الطلب نفسه.',{exact:true}).waitFor();
  await page.unroute(path);
  await coverage.checkpoint(page);await page.reload();
  panel=await inspect();
  const retry=panel.getByRole('button',{name:'إعادة التحقق من أمر الشراء المعلق',exact:true});
  await retry.waitFor();
  const response=page.waitForResponse(r=>path.test(new URL(r.url()).pathname)&&r.request().method()==='POST');
  await retry.click();
  const result=await response;
  assert.equal(result.status(),200);
  assert.deepEqual(result.request().postDataJSON(),input);
  assert.deepEqual(await result.json(),receipt);
  if(branchName){
   assert.ok(input.branchId);
   assert.equal(receipt.lot.branchId,input.branchId);
   assert.equal(receipt.receipt.branchId,input.branchId);
  }else assert.equal(input.branchId,undefined);
  await panel.getByText(new RegExp('^'+supplier+' · استُلم 1 من 3')).waitFor();
  await panel.getByRole('button',{name:'عرض دفعات الاستلام',exact:true}).click();
  await panel.getByText(new RegExp('LOT-BROWSER · 1 · 2090-12-31 · '+deliveryReference)).waitFor();
  console.log('PASS purchase lot receipt and lost-response recovery');
  await page.getByRole('button',{name:'البحث في استلامات الدفعات',exact:true}).click();
  await page.getByLabel('رمز الدفعة',{exact:true}).fill('LOT-BROWSER');
  const searchResponse=page.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/purchase-lots/search'));
  await page.getByRole('button',{name:'بحث الدفعة',exact:true}).click();
  const found=await searchResponse;
  assert.equal(found.status(),200);
  assert.ok((await found.json()).some(row=>row.requestId===receipt.lot.requestId));
  await page.getByText(new RegExp('مرجع الاستلام · '+deliveryReference)).waitFor();
  await page.getByRole('button',{name:'البحث في استلامات الدفعات',exact:true}).click();
  console.log('PASS store-wide lot search finds the recorded receipt');
  if(!branchName){
   const lotPanel=page.getByTestId('stock-lot-panel');
   await lotPanel.getByRole('button',{name:'أرصدة الدفعات المسجلة',exact:true}).click();
   await lotPanel.getByRole('button',{name:'تحديث أرصدة الدفعات',exact:true}).click();
   const lotRow=lotPanel.getByText(/^LOT-BROWSER · 1 /).first().locator('..');
   await lotRow.getByRole('button',{name:'تسجيل خفض الدفعة',exact:true}).click();
   await lotPanel.getByRole('button',{name:'مراجعة خفض الدفعة',exact:true}).click();
   const adjustPath=/\/stock\/lot-adjustments$/;
   let writes=0,original;
   await page.route(adjustPath,async route=>{
    writes++;original=route.request().postDataJSON();
    const response=await route.fetch();assert.equal(response.status(),200);await route.abort();
   });
   await lotPanel.getByRole('button',{name:'تأكيد خفض الدفعة',exact:true}).click();
   await lotPanel.getByText('النتيجة غير مؤكدة. أعد التحقق من العملية نفسها.',{exact:true}).waitFor();
   await page.unroute(adjustPath);
   await coverage.checkpoint(page);await page.reload();panel=await inspect();
   const restored=page.getByTestId('stock-lot-panel');
   await restored.getByRole('button',{name:'أرصدة الدفعات المسجلة',exact:true}).click();
   const replay=page.waitForResponse(r=>adjustPath.test(new URL(r.url()).pathname)&&r.request().method()==='POST');
   await restored.getByRole('button',{name:'إعادة التحقق من تعديل الدفعة',exact:true}).click();
   const response=await replay;assert.equal(response.status(),200);
   assert.deepEqual(response.request().postDataJSON(),original);assert.equal(writes,1);
   await restored.getByText('سُجّل خفض رصيد الدفعة. حدّث الأرصدة للاطلاع على النتيجة.',{exact:true}).waitFor();
   await panel.getByRole('button',{name:'عرض أوامر الشراء',exact:true}).click();
   console.log('PASS lot adjustment recovers the original request after a lost response');
  }
  const receivedRow=panel.getByText(new RegExp('^'+supplier+' · استُلم 1 من 3')).locator('..');
  await receivedRow.getByRole('button',{name:'تسجيل رفض تسليم',exact:true}).click();
  await panel.getByLabel('الكمية',{exact:true}).fill('1');
  await panel.getByLabel('مرجع التسليم',{exact:true}).fill('رفض-اختبار');
  await panel.getByLabel('سبب رفض التسليم',{exact:true}).fill('تالف');
  const rejectPath=/\/purchase-orders\/[^/]+\/rejections$/;
  let rejectedInput,rejectedResult;
  await page.route(rejectPath,async route=>{
   if(route.request().method()!=='POST'){await route.continue();return}
   rejectedInput=route.request().postDataJSON();
   const response=await route.fetch();assert.equal(response.status(),200);
   rejectedResult=await response.json();await route.abort();
  });
  await panel.getByRole('button',{name:'مراجعة رفض التسليم',exact:true}).click();
  await panel.getByRole('button',{name:'تأكيد',exact:true}).click();
  await panel.getByText('تعذر تأكيد النتيجة. أعد التحقق من الطلب نفسه.',{exact:true}).waitFor();
  await page.unroute(rejectPath);
  await coverage.checkpoint(page);await page.reload();panel=await inspect();
  const rejectReplay=page.waitForResponse(r=>rejectPath.test(new URL(r.url()).pathname)&&r.request().method()==='POST');
  await panel.getByRole('button',{name:'إعادة التحقق من أمر الشراء المعلق',exact:true}).click();
  const replayedReject=await rejectReplay;
  assert.equal(replayedReject.status(),200);
  assert.deepEqual(replayedReject.request().postDataJSON(),rejectedInput);
  assert.deepEqual(await replayedReject.json(),rejectedResult);
  await panel.getByText('سُجّل رفض التسليم دون إضافة المخزون.',{exact:true}).waitFor();
  await panel.getByText('رفض-اختبار · 1 · تالف',{exact:true}).waitFor();
  console.log('PASS rejected delivery is recovered without receiving stock');
  const purchased=panel.getByText(new RegExp('^'+supplier+' · استُلم 1 من 3'));
  await purchased.locator('..').getByRole('button',{name:'إلغاء المتبقي',exact:true}).click();
  const cancelPath=/\/purchase-orders\/[^/]+\/cancel$/;
  let cancelInput,cancelResult;
  await page.route(cancelPath,async route=>{
   cancelInput=route.request().postDataJSON();
   const result=await route.fetch();
   assert.equal(result.status(),200);
   cancelResult=await result.json();
   await route.abort();
  });
  await panel.getByRole('button',{name:'تأكيد إلغاء المتبقي',exact:true}).click();
  await panel.getByText('تعذر تأكيد النتيجة. أعد التحقق من الطلب نفسه.',{exact:true}).waitFor();
  await page.unroute(cancelPath);
  await coverage.checkpoint(page);await page.reload();
  panel=await inspect();
  const cancelResponse=page.waitForResponse(r=>cancelPath.test(new URL(r.url()).pathname)&&r.request().method()==='POST');
  await panel.getByRole('button',{name:'إعادة التحقق من أمر الشراء المعلق',exact:true}).click();
  const replay=await cancelResponse;
  assert.equal(replay.status(),200);
  assert.deepEqual(replay.request().postDataJSON(),cancelInput);
  assert.deepEqual(await replay.json(),cancelResult);
  assert.equal(cancelResult.cancelled,2);
  await panel.getByText(new RegExp('^'+supplier+' · استُلم 1 من 3')).locator('..')
   .getByText('أُلغي المتبقي · 2 '+receipt.receipt.unit,{exact:true}).waitFor();
  console.log('PASS purchase remainder cancellation and lost-response recovery');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error('Purchase order browser:',e.message);process.exitCode=1});
