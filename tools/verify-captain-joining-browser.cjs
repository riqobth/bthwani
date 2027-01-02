// Verify the public Captain application and authorized Operator review in the local synthetic market.
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
const port=process.env.BTHWANI_PORT||'60279';

(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:390,height:844}});
  const page=await context.newPage(),origin='http://captain.localhost:'+port;
  const name='كابتن تجربة '+randomUUID().slice(0,8);
  const requests=[];
  await context.route('**/captains/join-requests',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   requests.push(route.request().postDataJSON());
   if(requests.length===1){
    const saved=await route.fetch();
    assert.ok(saved.ok(),'Synthetic join must be saved before simulating a lost response');
    return route.abort('failed');
   }
   return route.continue();
  });
  await page.goto(origin+'/join');
  await page.getByRole('textbox',{name:'الاسم الكامل'}).fill(name);
  await page.getByRole('textbox',{name:'رقم الهاتف'}).fill('777000111');
  await page.getByRole('textbox',{name:'المدينة'}).fill('صنعاء');
  await page.getByRole('button',{name:'نقل الركاب',exact:true}).click();
  const car=page.getByRole('button',{name:'سيارة',exact:true});
  await car.focus();await page.keyboard.press('Enter');
  assert.equal(await car.getAttribute('aria-pressed'),'true');
  const consent=page.getByRole('button',{name:'أوافق على استخدام هذه البيانات لمراجعة طلب الانضمام والتواصل معي'});
  const submit=page.getByRole('button',{name:'إرسال طلب الانضمام'});
  assert.equal(await submit.isDisabled(),true);
  await consent.focus();await page.keyboard.press('Enter');
  const acknowledged=page.getByRole('button',{name:'تمت الموافقة على استخدام هذه البيانات لمراجعة طلب الانضمام والتواصل معي'});
  assert.equal(await acknowledged.getAttribute('aria-pressed'),'true');
  if(process.env.BTHWANI_JOIN_SCREENSHOT)await page.screenshot({path:process.env.BTHWANI_JOIN_SCREENSHOT,fullPage:true});
  await audit(page,page.locator('body'));
  await submit.click();
  await page.getByText(/لم تتأكد نتيجة الإرسال/).waitFor({timeout:30000});
  await submit.click();
  await page.getByText('تم استلام طلبك بنجاح').waitFor({timeout:30000});
  assert.equal(requests.length,2);
  assert.equal(requests[0].requestId,requests[1].requestId);
  assert.equal(requests[0].requestedService,'passenger');
  assert.equal(requests[1].requestedService,'passenger');
  await context.close();

  const operator=await login(browser,'operator');
  await operator.page.goto(operator.origin);
  await operator.page.getByRole('button',{name:'عرض تفاصيل طلبات انضمام كباتن جديدة'}).click({timeout:60000});
  const row=operator.page.getByRole('row').filter({hasText:name});
  await row.waitFor({timeout:30000});
  assert.ok((await row.textContent()).includes('سيارة'));
  await audit(operator.page,row);
  await operator.context.close();
  console.log('PASS Captain joining, consent, keyboard selection, lost-response retry, Operator direct review, RTL and axe');
 }finally{await browser.close()}
})().catch(error=>{console.error(error.message);process.exitCode=1});
