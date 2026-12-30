const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const customer=await login(browser,'customer'),operator=await login(browser,'operator'),merchant=await login(browser,'merchant');
  await customer.page.goto(`${customer.origin}/?subscriptions=1`,{waitUntil:'domcontentloaded',timeout:120000});
  const panel=customer.page.getByTestId('customer-subscriptions');
  await panel.getByRole('button',{name:/مراجعة الباقة/}).first()
   .or(panel.getByText('اشتراكك التجريبي')).waitFor({timeout:60000});
  await audit(customer.page,panel);
  const review=panel.getByRole('button',{name:/مراجعة الباقة/}).first();
  if(await review.isVisible()){
   await review.click();
   const consent=panel.getByRole('button',{name:'أوافق على شروط التجربة'});
   await consent.click();
   const requests=[];
   await customer.page.route('**/development/delivery-study/subscription',async route=>{
    if(route.request().method()!=='POST')return route.continue();
    requests.push(route.request().postDataJSON());
    if(requests.length===1){const response=await route.fetch();assert.ok(response.ok());await route.abort('failed')}
    else await route.continue();
   });
   await panel.getByRole('button',{name:'تأكيد الاشتراك التجريبي'}).click();
   await panel.getByRole('button',{name:'إعادة إرسال الطلب المحفوظ'}).click();
   await panel.getByText('اشتراكك التجريبي').waitFor({timeout:30000});
   assert.equal(requests.length,2);assert.deepEqual(requests[0],requests[1]);
  }
  await customer.page.reload({waitUntil:'domcontentloaded'});
  await panel.getByText('اشتراكك التجريبي').waitFor({timeout:60000});
  await operator.page.goto(`${operator.origin}/#/delivery-subscriptions`,{waitUntil:'domcontentloaded',timeout:120000});
  const workspace=operator.page.getByRole('region',{name:'اشتراكات التوصيل'});
  await workspace.getByText('الباقات التجريبية المشتركة').waitFor({timeout:60000});
  await audit(operator.page,workspace);
  const price=workspace.locator('#basic-price'),initial=Number(await price.inputValue());
  const requests=[];
  await operator.page.route('**/development/delivery-study/operator/basic',async route=>{
   requests.push(route.request().postDataJSON());
   if(requests.length===1){const response=await route.fetch();assert.ok(response.ok());await route.abort('failed')}
   else await route.continue();
  });
  await price.fill(String(initial+1));
  await workspace.getByRole('button',{name:'حفظ الباقة الأساسية'}).click();
  await workspace.getByRole('button',{name:'إعادة إرسال طلب الحفظ'}).click();
  await workspace.getByText('حُفظت شروط الباقة التجريبية.').waitFor();
  assert.equal(requests.length,2);assert.deepEqual(requests[0],requests[1]);
  await price.fill(String(initial));
  const restored=operator.page.waitForResponse(r=>r.url().endsWith('/development/delivery-study/operator/basic')&&r.request().method()==='PUT');
  await workspace.getByRole('button',{name:'حفظ الباقة الأساسية'}).click();
  assert.ok((await restored).ok());
  await workspace.getByText('حُفظت شروط الباقة التجريبية.').waitFor();
  await customer.page.reload({waitUntil:'domcontentloaded'});
  await panel.getByText('اشتراكك التجريبي').waitFor({timeout:60000});
  await merchant.page.goto(`${merchant.origin}/promotions`,{waitUntil:'domcontentloaded',timeout:120000});
  const store=merchant.page.getByRole('button',{name:'مخبز التجربة',exact:true});
  if(await store.isVisible())await store.click();
  const tab=merchant.page.getByRole('button',{name:'اشتراكات التوصيل'});
  await tab.waitFor({timeout:60000});await tab.click();
  await merchant.page.getByText('تبقى عروض متجرك وكوبوناته مستقلة عن اشتراك التوصيل.').waitFor({timeout:60000});
  await audit(merchant.page,merchant.page.getByText('تبقى عروض متجرك وكوبوناته مستقلة عن اشتراك التوصيل.').locator('..'));
  console.log('PASS durable subscription consent, plan editing, replay, reload and Arabic RTL/axe across applications');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
