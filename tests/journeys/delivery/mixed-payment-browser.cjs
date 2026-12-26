const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

(async()=>{
 const {store,item,credentials,resumeOrder}=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 let current;
 const origin=role=>'http://'+role+'.localhost:60279';
 const button=(page,name)=>page.getByRole('button',{name,exact:true});
 async function login(role){
  const page=await browser.newPage({viewport:role==='operator'?{width:1280,height:800}:{width:390,height:844}});
  current=page;
  await page.goto(origin(role)+(role==='customer'?'/?account=1':''));
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[role][0]);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[role][1]);
  await button(page,'دخول').click();
  if(role==='customer')await button(page,'تسجيل الخروج').waitFor({timeout:30000});
  return page;
 }
 try{
  const customer=await login('customer');
  let order;
  if(resumeOrder){
   order={id:resumeOrder};
   await customer.goto(origin('customer')+'/?orders=1');
   await customer.getByTestId('customer-history-order-'+order.id).waitFor({timeout:30000});
  }else{
  await customer.goto(origin('customer')+'/store/'+store);
  await customer.getByTestId('market-offer-'+item).getByRole('button',{name:/^إضافة /}).click();
  const mixed=customer.getByTestId('checkout-mixed-payment');
  await mixed.waitFor({timeout:30000});
  await button(customer,'كابتن بثواني').click();
  await customer.getByLabel('اسم المستلم',{exact:true}).fill('مستلم الاختبار');
  await customer.getByLabel('عنوان التوصيل',{exact:true}).fill('شارع الاختبار');
  await customer.getByLabel('المبلغ من المحفظة',{exact:true}).fill('3.00');
  await mixed.getByText(/3\.00 YER/).waitFor();
  await mixed.getByText(/2\.00 YER/).waitFor();
  assert.ok(await button(customer,'تأكيد الطلب').isDisabled());
  await button(customer,'اعتماد تقسيم الدفع').click();
  await button(customer,'أؤكد تفاصيل الطلب النقدي').click();
  assert.ok(await button(customer,'تأكيد الطلب').isEnabled());
  // Change the split after confirmation. The original consent must be invalidated.
  await customer.getByLabel('المبلغ من المحفظة',{exact:true}).fill('2.00');
  assert.ok(await button(customer,'تأكيد الطلب').isDisabled());
  await customer.getByLabel('المبلغ من المحفظة',{exact:true}).fill('3.00');
  await button(customer,'اعتماد تقسيم الدفع').click();
  await button(customer,'أؤكد تفاصيل الطلب النقدي').click();
  const placed=customer.waitForResponse(r=>new URL(r.url()).pathname==='/orders'&&r.request().method()==='POST');
  await button(customer,'تأكيد الطلب').click();
  const response=await placed;
  assert.equal(response.status(),200,'Mixed checkout HTTP status');
  const input=response.request().postDataJSON();order=await response.json();
  assert.equal(input.paymentMode,'mixed');assert.equal(input.walletMinor,300);assert.equal(input.riskConfirmed,true);
  assert.deepEqual(order.paymentSplit,{walletMinor:300,cashMinor:200,currency:'YER',state:'unpaid'});
  await button(customer,'عرض إيصال الطلب رقم '+order.id).click();
  const receipt=customer.getByTestId('customer-order-receipt');
  await receipt.getByText('حصة المحفظة · 3.00 YER',{exact:true}).waitFor();
  await receipt.getByText('حصة النقد · 2.00 YER',{exact:true}).waitFor();
  const downloading=customer.waitForEvent('download');
  await button(receipt,'تنزيل أو مشاركة ملخص الطلب').click();
  const download=await downloading;
  const summary=readFileSync(await download.path(),'utf8');
  assert.ok(summary.includes('حصة المحفظة: 3.00 YER'));
  assert.ok(summary.includes('حصة النقد: 2.00 YER'));
  assert.ok(summary.endsWith('حالة التقسيم: بانتظار حجز حصة المحفظة'));
  await button(customer,'العودة إلى طلباتي').click();
  const customerOrder=customer.getByTestId('customer-history-order-'+order.id);
  await button(customerOrder,'الدفع بالمحفظة').click();
  const paid=customer.waitForResponse(r=>new URL(r.url()).pathname==='/orders/'+order.id+'/pay'&&r.request().method()==='POST');
  await customerOrder.getByRole('button',{name:/^تأكيد حجز /}).click();
  assert.equal((await paid).status(),200);
  await customerOrder.getByText('حصة المحفظة محجوزة والنقد مستحق عند التسليم',{exact:true}).waitFor();
  assert.ok(await customer.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
  console.log('PASS Customer mixed review, consent invalidation, checkout and exact wallet hold');
  }

  const customerOrder=customer.getByTestId('customer-history-order-'+order.id);
  const merchant=await login('merchant');
  await button(merchant,'تغيير المتجر').waitFor({timeout:30000});
  await button(merchant,'تغيير المتجر').click();
  await button(merchant,'متجر اختبار الدفع المختلط').click();
  await button(merchant,'تغيير المتجر').getByText('متجر اختبار الدفع المختلط',{exact:true}).waitFor({timeout:30000});
  await button(merchant,'الطلبات').click();
  const card=merchant.getByText(new RegExp('طلب #'+order.id+' —')).locator('..');
  await card.getByText('المحفظة · 3.00 YER',{exact:true}).waitFor({timeout:30000});
  await card.getByText('النقد · 2.00 YER',{exact:true}).waitFor();
  if(await button(card,'قبول الطلب').isVisible()){
   const accepted=merchant.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/orders/'+order.id+'/transition')&&r.request().method()==='POST');
   await button(card,'قبول الطلب').click();
   assert.equal((await accepted).status(),200);
   await button(card,'تجهيز الطلب').waitFor();
  }
  if(await button(card,'تجهيز الطلب').isVisible()){
   const prepared=merchant.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/orders/'+order.id+'/transition')&&r.request().method()==='POST');
   await button(card,'تجهيز الطلب').click();
   assert.equal((await prepared).status(),200);
  }
  if(!resumeOrder){
   await button(customer,'تحديث الآن').click();
   const requestDelivery=button(customerOrder,'طلب التوصيل وتحصيل حصة النقد');
   await requestDelivery.waitFor({timeout:30000});
   const requested=customer.waitForResponse(r=>new URL(r.url()).pathname==='/orders/'+order.id+'/delivery'&&r.request().method()==='POST');
   await requestDelivery.click();
   assert.equal((await requested).status(),200);
  }
  console.log('PASS Merchant sees split, accepts and prepares; Customer requests delivery');

  const captain=await login('captain');
  await captain.getByText('طلب رقم '+order.id,{exact:true}).waitFor({timeout:30000});
  await captain.getByText(/المبلغ المطلوب تحصيله عند التسليم/).waitFor();
  assert.ok((await captain.getByText(/المبلغ المطلوب تحصيله عند التسليم/).innerText()).includes('2.00 YER'));
  if(await button(captain,'قبول المهمة').isVisible())await button(captain,'قبول المهمة').click();
  await captain.getByText('بانتظار إذن المتجر',{exact:true}).waitFor({timeout:30000});
  console.log('PASS Captain sees only the cash share and accepts the mission');

  const operator=await login('operator');
  await openOperatorSection(operator,'متابعة الطلبات');
  await operator.getByLabel('رقم الطلب',{exact:true}).fill(String(order.id));
  const searched=operator.waitForResponse(r=>new URL(r.url()).pathname==='/operator/orders/monitor'&&
   new URL(r.url()).searchParams.get('orderId')===String(order.id)&&r.request().method()==='GET');
  await button(operator,'بحث').click();
  assert.equal((await searched).status(),200);
  await operator.waitForURL(url=>new URLSearchParams(url.hash.split('?')[1]??'').get('orderId')===String(order.id));
  const row=operator.getByRole('row').filter({has:operator.getByText('#'+order.id,{exact:true})});
  await button(row,'التفاصيل').click({timeout:30000});
  await operator.getByText('الطلب #'+order.id,{exact:true}).waitFor({timeout:30000});
  await operator.getByText('حصة المحفظة',{exact:true}).waitFor();
  await operator.getByText('3.00 YER',{exact:true}).waitFor();
  await operator.getByText('2.00 YER',{exact:true}).waitFor();
  console.log('PASS Operator verifies both payment shares in order details');

  await merchant.getByRole('button',{name:'تحديث الطلبات والتوصيل',exact:true}).click();
  const authorize=button(card,'السماح بالاستلام');
  await authorize.waitFor({timeout:30000});
  const authorized=merchant.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/orders/'+order.id+'/transition')&&r.request().method()==='POST');
  await authorize.click();
  assert.equal((await authorized).status(),200);
  await button(captain,'تحديث الآن').click();
  const pickup=button(captain,'استلمت الطلب من المتجر');
  await pickup.waitFor({timeout:30000});
  await pickup.click();
  await button(captain,'عرض رمز التسليم').click({timeout:30000});
  const proof=await captain.getByText(/^[0-9a-f]{8}$/).innerText();
  await button(customer,'تحديث الآن').click();
  await customerOrder.getByLabel('رمز التسليم').fill(proof);
  const received=customer.waitForResponse(r=>new URL(r.url()).pathname==='/orders/'+order.id+'/delivery'&&r.request().method()==='POST');
  await button(customerOrder,'تأكيد استلام الطلب').click();
  assert.equal((await received).status(),200);
  await button(captain,'المزيد').click();
  await button(captain,'العهدة').click();
  const custody=captain.getByTestId('captain-cod-order-'+order.id);
  await custody.waitFor({timeout:30000});
  await custody.getByText('2.00 YER',{exact:true}).waitFor();
  assert.equal(await custody.getByText('5.00 YER',{exact:true}).count(),0);
  const collected=captain.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname.endsWith('/cod-collect'));
  await button(custody,'تأكيد استلام النقد').click();
  const collection=await collected;
  assert.equal(collection.status(),200);
  await button(operator,'تحديث تفاصيل الطلب').click();
  await operator.getByText('تم تحصيل النقد',{exact:true}).waitFor({timeout:30000});
  await button(operator,'مراجعة تسوية الطلب').click();
  const settle=button(operator,'تسوية الطلب');
  await settle.waitFor({timeout:30000});
  await settle.click();
  await button(operator,'تأكيد التسوية').click();
  await operator.getByText(new RegExp('تمت تسوية الطلب رقم '+order.id)).waitFor({timeout:30000});
  console.log('PASS Delivery proof, cash custody and Operator settlement');
 }catch(error){
  if(current)console.error('Visible page:',(await current.locator('body').innerText().catch(()=>'' )).slice(-3000));
  throw error;
 }finally{await browser.close()}
})().catch(error=>{console.error(error.message);process.exitCode=1});
