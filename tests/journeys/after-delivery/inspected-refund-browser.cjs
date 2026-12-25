const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');

let phase='startup';
const partial=process.argv.includes('--partial');
const coupon=process.argv.includes('--coupon');
const refundPath=partial?'synthetic-partial-refund':'synthetic-refund';
(async()=>{
 const [origins,customer,merchant,operator,order,storeName,item,extraItem]=JSON.parse(readFileSync(0,'utf8'));
 for(const role of ['customer','merchant','operator'])
  assert.match(origins[role],new RegExp(`^http://${role}\\.localhost:[0-9]+$`));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 const open=async(role,[email,password],target='/')=>{
  const page=await browser.newPage({viewport:role==='operator'?{width:1280,height:800}:{width:390,height:844}});
  await serveFixtureRole(page,origins[role],role,{gateway:true});
  await coverage.start(page,role,origins[role]);
  await page.goto(origins[role]+target);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  return page;
 };
 try{
  phase='Operator preview and lost response';
  const op=await open('operator',operator);
  await openOperatorSection(op,'أدلة دفع المرتجعات');
  const row=op.getByRole('row').filter({hasText:`طلب ${order.id} · متجر`})
   .filter({hasText:'خبز بر'});
  try{await row.getByRole('button',{name:'مراجعة الاسترداد',exact:true}).click();}
  catch(error){
   console.error('Synthetic refund evidence rows:',await op.getByRole('row').allTextContents());
   throw error;
  }
  await op.getByText('مصدر الاسترداد من رصيد التاجر',{exact:true}).waitFor();
  await op.getByText('مصدر الاسترداد من إيراد المنصة',{exact:true}).waitFor();
  if(coupon){
   for(const [label,amount] of [
    ['المبلغ إلى رصيد العميل','4.00 YER'],
    ['مصدر الاسترداد من رصيد التاجر','3.84 YER'],
    ['مصدر الاسترداد من إيراد المنصة','0.16 YER']
   ])await op.getByText(label,{exact:true}).locator('..').getByText(amount,{exact:true}).waitFor();
  }
  if(partial){
   await op.getByText('الكمية المفحوصة للإرجاع',{exact:true}).waitFor();
   await op.getByText(process.argv.includes('--multiline')?'2 من 2':'1 من 2',{exact:true}).waitFor();
  }
  let writes=0;
  const endpoint=`/operator/orders/${order.id}/items/${item}/${refundPath}`;
  await op.route(url=>url.pathname===endpoint,async route=>{
   if(route.request().method()!=='PUT'){await route.continue();return;}
   writes++;
   const response=await route.fetch();
   assert.equal(response.status(),200);
   await route.abort('failed');
  });
  await op.getByRole('button',{name:'مراجعة وتأكيد الاسترداد',exact:true}).click();
  if(partial)await op.getByText('أؤكد التحقق من الكمية المرتجعة ومن مصادر التمويل والمبلغ الموضّح.',{exact:true}).waitFor();
  await op.getByRole('button',{name:'تأكيد تسجيل الاسترداد',exact:true}).click();
  await op.getByText('تم التحقق من الاسترداد المسجّل دون تكرار الإجراء.',{exact:true}).waitFor();
  const receipt=op.getByText(/^مسجّل · مرجع القيد /);
  await receipt.waitFor();
  const original=await receipt.textContent();
  const amount=coupon?'4.00':partial&&!extraItem?'2.50':'5.00';
  const credited=op.getByText('المبلغ إلى رصيد العميل',{exact:true}).locator('..').getByText(amount+' YER',{exact:true});
  await credited.waitFor();
  const reread=op.waitForResponse(response=>new URL(response.url()).pathname===endpoint&&response.request().method()==='GET');
  await op.getByRole('button',{name:'إعادة قراءة الحالة',exact:true}).click();
  assert.equal((await reread).status(),200);
  await credited.waitFor();
  assert.equal(await receipt.textContent(),original);
  assert.equal(await op.getByRole('button',{name:'مراجعة وتأكيد الاسترداد',exact:true}).count(),0);
  assert.equal(writes,1);
  if(process.argv.includes('--multiline')){
   await op.getByRole('button',{name:'إغلاق',exact:true}).click();
   const extra=op.getByRole('row').filter({hasText:`طلب ${order.id} · متجر`}).filter({hasText:'صنف إضافي'});
   await extra.getByRole('button',{name:'مراجعة الاسترداد',exact:true}).click();
   await op.getByText('1 من 1',{exact:true}).waitFor();
   await op.getByRole('button',{name:'مراجعة وتأكيد الاسترداد',exact:true}).click();
   await op.getByRole('button',{name:'تأكيد تسجيل الاسترداد',exact:true}).click();
   await op.getByText('سُجّل الاسترداد في الرصيد الداخلي.',{exact:true}).waitFor();
   assert.ok(extraItem);
  }

  phase='Customer durable read and retry';
  const buyer=await open('customer',customer,'/?order='+order.id);
  const verifyReadback=async(page,role)=>{
   const line=page.getByTestId(`refund-${order.id}-${item}`);
   const other=page.getByTestId(`refund-${order.id}-${extraItem}`);
   const refresh=line.getByRole('button',{name:'تحديث سجل الاسترداد — خبز بر',exact:true});
   const recorded=line.getByText('مسجّل',{exact:true});
   await line.getByText('الاسترداد إلى الرصيد الداخلي',{exact:true}).waitFor();
   await recorded.waitFor();
   const expected=line.getByText(`المبلغ ${amount} YER`,{exact:true});
   await expected.waitFor();
   if(extraItem)await other.getByText('المبلغ 1.25 YER',{exact:true}).waitFor();
   await page.route(url=>url.pathname===`/${role}/orders/${order.id}/items/${item}/${refundPath}`,
    route=>route.fulfill({status:503,json:{code:'unavailable'}}),{times:1});
   await refresh.click();
   await line.getByText('تعذّر قراءة سجل الاسترداد.',{exact:true}).waitFor();
   await line.getByText(/خبز بر · الكمية المرتجعة/).waitFor();
   assert.equal(await recorded.count(),0);
   if(extraItem)assert.equal(await other.getByText('مسجّل',{exact:true}).count(),1);
   await refresh.click();
   await recorded.waitFor();
   await expected.waitFor();
   if(extraItem)assert.equal(await page.getByText('مسجّل',{exact:true}).count(),2);
  }
  await verifyReadback(buyer,'customer');

  phase='Merchant durable read';
  const seller=await open('merchant',merchant);
  await openMerchantSection(seller,'الطلبات',storeName);
  const lookup=seller.getByTestId('merchant-order-lookup');
  await lookup.getByLabel('رقم الطلب',{exact:true}).fill(String(order.id));
  await lookup.getByRole('button',{name:'البحث برقم الطلب',exact:true}).click();
  await verifyReadback(seller,'merchant');
 }catch(error){throw new Error(`Inspected refund browser failed during ${phase}`,{cause:error});}
 finally{try{await coverage.finishAll();}finally{await browser.close();}}
})().catch(error=>{console.error(error);process.exitCode=1;});
