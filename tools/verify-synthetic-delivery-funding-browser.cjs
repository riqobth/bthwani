const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');

(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const operator=await login(browser,'operator');
  await operator.page.goto(operator.origin+'/#/ledger?view=synthetic-delivery-funding',
   {waitUntil:'domcontentloaded',timeout:120000});
  const panel=operator.page.getByTestId('synthetic-delivery-funding');
  const amount=panel.locator('#synthetic-delivery-cap');
  await amount.waitFor({timeout:60000});
  await audit(operator.page,panel);
  const initial=await amount.inputValue();
  const changed=(Number(initial)+1).toFixed(2);
  const requests=[];
  await operator.page.route('**/operator/finance/synthetic-delivery-funding',async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   requests.push(route.request().postDataJSON());
   if(requests.length===1){const response=await route.fetch();assert.ok(response.ok());await route.abort('failed')}
   else await route.continue();
  });
  await amount.fill(changed);
  await panel.getByRole('button',{name:'مراجعة الميزانية'}).click();
  await panel.getByRole('button',{name:'تأكيد التعديل'}).click();
  await panel.getByRole('button',{name:'إعادة إرسال الطلب المحفوظ'}).click();
  await panel.getByText('تم حفظ الميزانية التجريبية.').waitFor();
  assert.equal(requests.length,2);assert.deepEqual(requests[0],requests[1]);
  await amount.fill(initial);
  await panel.getByRole('button',{name:'مراجعة الميزانية'}).click();
  const restored=operator.page.waitForResponse(r=>r.url().endsWith('/operator/finance/synthetic-delivery-funding')&&r.request().method()==='PUT');
  await panel.getByRole('button',{name:'تأكيد التعديل'}).click();
  assert.ok((await restored).ok());
  await operator.page.reload({waitUntil:'domcontentloaded'});
  await amount.waitFor({timeout:60000});
  assert.equal(await amount.inputValue(),initial);
  await audit(operator.page,panel);
  console.log('PASS synthetic delivery funding revision, replay, reload and Arabic RTL/axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
