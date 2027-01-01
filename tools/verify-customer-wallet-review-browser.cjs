// Read-only review against an unpaid synthetic order. Never submits payment.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {origin,context,page}=await login(browser,'customer');
  const response=await context.request.get(origin+'/orders');
  assert.equal(response.status(),200);
  const order=(await response.json()).find(o=>o.paymentStatus==='unpaid'&&
   ['pending','accepted','ready'].includes(o.status)&&o.totalMinor>0);
  assert.ok(order,'Synthetic unpaid order required');
  await page.setViewportSize({width:390,height:844});
  await page.goto(origin+'/?orders=1');
  const card=page.getByTestId('customer-history-order-'+order.id);
  await card.getByRole('button',{name:'الدفع بالمحفظة'}).click({timeout:60000});
  await card.getByText('المبلغ المطلوب حجزه',{exact:false}).waitFor();
  await card.getByText('الرصيد المتاح',{exact:false}).waitFor();
  await audit(page,card);
  await card.getByRole('button',{name:'تراجع'}).click();
  await card.getByRole('button',{name:'الدفع بالمحفظة'}).waitFor();
  let mode='short';
  await page.route('**/wallet',async route=>{
   if(mode==='unavailable')return route.fulfill({status:503,json:{error:'synthetic unavailable'}});
   return route.fulfill({status:200,json:[{accountId:1,currency:order.currency,
    balanceMinor:mode==='short'?0:order.totalMinor}]});
  });
  await card.getByRole('button',{name:'الدفع بالمحفظة'}).click();
  await card.getByText('الرصيد غير كافٍ',{exact:false}).waitFor();
  const confirm=card.getByRole('button',{name:/تأكيد حجز/});
  assert.equal(await confirm.isDisabled(),true);
  await card.getByRole('button',{name:'عرض المحفظة'}).waitFor();
  mode='unavailable';
  await card.getByRole('button',{name:'إعادة التحقق من الرصيد'}).click();
  await card.getByText('تعذّر عرض الرصيد الآن',{exact:false}).waitFor();
  mode='sufficient';
  await card.getByRole('button',{name:'إعادة التحقق من الرصيد'}).click();
  await card.getByText('الرصيد المتاح',{exact:false}).waitFor();
  assert.equal(await confirm.isEnabled(),true);
  await card.getByRole('button',{name:'تراجع'}).click();
  mode='short';
  await page.goto(origin+'/store/1');
  await page.getByRole('button',{name:/^إضافة خبز بر · رغيف$/}).click({timeout:60000});
  const checkout=page.getByTestId('checkout-wallet-balance');
  const invoice=page.getByRole('button',{name:/عرض الفاتورة/});
  await checkout.or(invoice).first().waitFor();
  if(!await checkout.isVisible()&&await invoice.isVisible())await invoice.click();
  await checkout.getByText('إضافية في المحفظة',{exact:false}).waitFor();
  await audit(page,checkout);
  console.log('PASS order and checkout wallet review, shortfall, recovery, Arabic RTL and scoped axe without payment');
 }finally{await browser.close()}
})().catch(error=>{console.error(error);process.exitCode=1});
