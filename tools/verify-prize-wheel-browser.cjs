// Local synthetic profile only. A draw is durable and is replayed on later runs.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const customer=await login(browser,'customer'),operator=await login(browser,'operator');
  await customer.page.goto(`${customer.origin}/?subscriptions=1`,{waitUntil:'domcontentloaded',timeout:120000});
  const wheel=customer.page.getByTestId('synthetic-prize-wheel');
  await audit(customer.page,wheel);
  const spin=wheel.getByRole('button',{name:'تدوير عجلة الجوائز التجريبية'});
  const canSpin=await spin.isVisible();
  await customer.page.evaluate(()=>{window.wheelClicks=0;document.addEventListener('click',()=>window.wheelClicks++,true)});
  if(canSpin)await spin.click();
  const result=wheel.getByText(/نتيجتك المحفوظة/);
  await result.waitFor({timeout:30000});const saved=await result.textContent();
  assert.equal(await customer.page.evaluate(()=>window.wheelClicks),canSpin?1:0);
  await customer.page.reload({waitUntil:'domcontentloaded'});
  await result.waitFor({timeout:60000});assert.equal(await result.textContent(),saved);
  await operator.page.goto(`${operator.origin}/#/feature-feasibility`,{waitUntil:'domcontentloaded',timeout:120000});
  const panel=operator.page.locator('section[aria-label="دراسات الجدوى"]');
  await panel.getByText('النقاط المتبقية',{exact:true}).waitFor({timeout:60000});
  await audit(operator.page,panel);
  const cap=panel.getByRole('spinbutton',{name:'الميزانية الجديدة بالنقاط'});
  const initial=Number(await cap.inputValue());
  assert.ok(initial>0&&initial<1000000);
  const requests=[];
  await operator.page.route('**/operator/development/prize-wheel/budget',async route=>{
   requests.push(route.request().postDataJSON());
   if(requests.length===1){const response=await route.fetch();assert.ok(response.ok());await route.abort('failed')}
   else await route.continue();
  });
  await cap.fill(String(initial+1));
  await panel.getByRole('button',{name:'مراجعة الميزانية'}).click();
  await panel.getByRole('button',{name:'تأكيد التعديل'}).click();
  await panel.getByText('لم تتأكد النتيجة. أعد إرسال الطلب نفسه بعد استعادة الاتصال.').waitFor();
  await panel.getByRole('button',{name:'إعادة إرسال الطلب المحفوظ'}).click();
  await panel.getByText('تم حفظ الميزانية التجريبية.').waitFor();
  assert.equal(requests.length,2);assert.deepEqual(requests[0],requests[1]);
  await cap.fill(String(initial));
  await panel.getByRole('button',{name:'مراجعة الميزانية'}).click();
  await panel.getByRole('button',{name:'تأكيد التعديل'}).click();
  await panel.getByText('تم حفظ الميزانية التجريبية.').waitFor();
  assert.equal(requests.length,3);
  console.log(`PASS synthetic wheel draw, budget conflict recovery, operator aggregate, Arabic RTL and axe; draw clicks: ${canSpin?1:0}`);
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
