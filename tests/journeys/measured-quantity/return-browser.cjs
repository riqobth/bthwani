const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');

const button=(page,name)=>page.getByRole('button',{name,exact:true});
const money=(minor,currency)=>`${Math.floor(minor/100).toLocaleString('en-US')}.${String(minor%100).padStart(2,'0')} ${currency}`;
let phase='startup';
(async()=>{
 const [origin,merchant,operator,orderId,itemId,storeId,storeName,title,quantity,versionAmounts]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 assert.equal(quantity.currency,'YER');
 const browser=await launchBrowser(),coverage=new BrowserCoverage();
 async function login(role,[email,password]){
  const page=await browser.newPage({viewport:role==='operator'?{width:1280,height:800}:{width:390,height:844}});
  await serveFixtureRole(page,origin,role);
  await coverage.start(page,role,origin);
  await page.goto(origin+'/');
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await button(page,'دخول').click();
  if(role==='operator')await page.getByLabel('البحث في الأقسام والمتاجر والحملات وحالات الدعم',{exact:true}).waitFor();
  else await button(page,'نظرة عامة').waitFor();
  return page;
 }
 try{
  phase='Merchant opens measured return';
  const seller=await login('merchant',merchant);
  await openMerchantSection(seller,'الطلبات',storeName);
  const lookup=seller.getByTestId('merchant-order-lookup');
  await lookup.getByLabel('رقم الطلب',{exact:true}).fill(String(orderId));
  await lookup.getByRole('button',{name:'البحث برقم الطلب',exact:true}).click();
  const line=seller.getByRole('button').filter({hasText:title}).filter({hasText:`${quantity.requestedBase} ${quantity.baseUnit}`});
  await line.waitFor();
  await line.click();
  const input=seller.getByLabel('الكمية المستلمة فعليًا',{exact:true});
  await input.fill(String(quantity.requestedBase-1));
  assert.ok(await button(seller,'تأكيد الاستلام الفعلي').isDisabled(),'Partial measured return must stay blocked');
  await input.fill(String(quantity.requestedBase));
  const path=`/stores/${storeId}/orders/${orderId}/returns/${itemId}`;
  const writes=[];
  const matchesReturn=url=>url.pathname===path;
  await seller.route(matchesReturn,async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   const body=route.request().postDataJSON();
   writes.push(body);
   if(body.action==='receive'){
    assert.deepEqual(body,{action:'receive',measurement:{kind:quantity.kind,receivedBase:quantity.requestedBase}});
    const response=await route.fetch();assert.equal(response.status(),200);
    return route.abort('failed');
   }
   assert.deepEqual(body,{action:'inspect',condition:'apparently_intact',
    measurement:{kind:quantity.kind,receivedBase:quantity.requestedBase}});
   return route.continue();
  });
  phase='Merchant recovers committed physical receipt';
  await button(seller,'تأكيد الاستلام الفعلي').click();
  await seller.getByText('تم التحقق من السجل بعد إعادة القراءة.',{exact:true}).waitFor();
  assert.equal(writes.length,1,'Lost receipt must be recovered by reading');
  await line.click();
  await button(seller,'سليم ظاهريًا').click();
  phase='Merchant records measured inspection';
  await button(seller,'حفظ نتيجة الفحص').click();
  await seller.getByText('تم تسجيل نتيجة الفحص.',{exact:true}).waitFor();
  assert.equal(writes.length,2);
  await seller.unroute(matchesReturn);

  phase='Operator reviews exact measured evidence';
  const op=await login('operator',operator);
  await openOperatorSection(op,'أدلة دفع المرتجعات');
  const row=op.getByRole('row').filter({hasText:`طلب ${orderId} · متجر`}).filter({hasText:title});
  await row.getByText(new RegExp(`${quantity.requestedBase} ${quantity.baseUnit} مستلمة بالكامل`)).waitFor();
  await row.getByText(`السعر لكل ${quantity.basisBase} ${quantity.baseUnit} · ${money(quantity.rateMinor,quantity.currency)}`,{exact:true}).waitFor();
  await row.getByText(`إصدار العرض ${quantity.offerRevision}`,{exact:true}).waitFor();
  const review=button(row,'توثيق المراجعة');
  await review.click();
  await button(op,'رجوع').click();
  let attestWrites=0;
  const attestPath=`/operator/returns/${orderId}/items/${itemId}/evidence-attestation`;
  await op.route(url=>url.pathname===attestPath,async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   attestWrites++;
   const body=route.request().postDataJSON();
   assert.match(body.version,/^[a-f0-9]{64}$/);
   assert.deepEqual(body.measuredQuantity,quantity);
   assert.equal(Object.keys(body).length,2);
   const response=await route.fetch();assert.equal(response.status(),200);
   return route.abort('failed');
  });
  assert.equal(attestWrites,0);
  await review.click();
  const popover=op.locator('.ant-popover:visible');
  const confirmation=await popover.innerText();
  for(const text of [`${quantity.requestedBase} ${quantity.baseUnit}`,
   money(quantity.rateMinor,quantity.currency),money(quantity.amountMinor,quantity.currency)])
   assert.ok(confirmation.includes(text),`Missing reviewed value ${text}`);
  phase='Operator attests and recovers the exact proof';
  await button(op,'تأكيد التوثيق').click();
  await row.getByText('موثّقة لهذه النسخة',{exact:true}).waitFor();
  await op.getByText('تم التحقق من توثيق المراجعة دون تكرار الإجراء.',{exact:true}).waitFor();
  assert.equal(attestWrites,1);

  phase='Operator reviews eligible full refund';
  await button(row,'مراجعة الاسترداد').click();
  const modal=op.getByRole('dialog');
  for(const [label,minor] of [
   ['المبلغ إلى رصيد العميل',quantity.amountMinor],
   ['الدفع الأصلي من الرصيد الداخلي',quantity.amountMinor],
   ['مصدر الاسترداد من رصيد التاجر',versionAmounts.merchantMinor],
   ['مصدر الاسترداد من إيراد المنصة',versionAmounts.platformMinor],
  ])await modal.getByText(label,{exact:true}).locator('..').getByText(money(minor,quantity.currency),{exact:true}).waitFor();
  let refundWrites=0;
  const refundPath=`/operator/orders/${orderId}/items/${itemId}/synthetic-refund`;
  await op.route(url=>url.pathname===refundPath,async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   refundWrites++;
   const body=route.request().postDataJSON();
   assert.equal(body.reason,'full_return_verified');
   assert.match(body.version,/^[a-f0-9]{64}$/);
   const response=await route.fetch();assert.equal(response.status(),200);
   return route.abort('failed');
  });
  await button(modal,'مراجعة وتأكيد الاسترداد').click();
  await button(modal,'تأكيد تسجيل الاسترداد').click();
  await modal.getByText('تم التحقق من الاسترداد المسجّل دون تكرار الإجراء.',{exact:true}).waitFor();
  assert.equal(refundWrites,1);
  await button(modal,'إغلاق').click();
  await coverage.finishAll();
  console.log(JSON.stringify({receiptWrites:writes.length,attestWrites,refundWrites,refundVerified:true}));
 }catch(error){throw new Error(`Measured return browser failed during ${phase}`,{cause:error});}
 finally{await browser.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
