// Run once against a completed synthetic delivery in the local profile.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
const id=Number(process.env.ORDER_ID);
if(!Number.isSafeInteger(id)||id<1)throw Error('Provide the synthetic completed ORDER_ID');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const customer=await login(browser,'customer'),captain=await login(browser,'captain');
  const endpoint=customer.origin+'/me/order-delivery-ratings/'+id;
  const initial=await customer.context.request.get(endpoint);assert.ok(initial.ok());
  const rating=await initial.json();assert.equal(rating.eligible,true);
  if(rating.score===null){
   const written=await customer.context.request.put(endpoint,{headers:{Origin:customer.origin},data:{score:4}});
   assert.ok(written.ok(),'Save synthetic rating '+written.status());
  }else assert.equal(rating.score,4);
  const {page,origin}=captain;
  await page.goto(origin+'/?page=history');
  const history=page.getByTestId('captain-mission-history');
  const open=history.getByRole('button',{name:'عرض تقييم التوصيل'}).first();
  await open.click({timeout:60000});
  await history.getByRole('button',{name:'الاعتراض على التقييم'}).click({timeout:30000});
  await history.getByLabel('سبب الاعتراض').fill('مراجعة تقييم التوصيل التجريبي');
  await audit(page,history);
  let attempts=0,command;
  await page.route('**/captain/appeals',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   attempts++;
   if(attempts===1){command=route.request().postDataJSON();const r=await route.fetch();assert.ok(r.ok());return route.abort('failed')}
   assert.deepEqual(route.request().postDataJSON(),command);return route.continue();
  });
  await history.getByRole('button',{name:'إرسال الاعتراض'}).click();
  await history.getByText('لم نتأكد من نتيجة الإرسال. أعد المحاولة بالبيانات نفسها.').waitFor();
  await history.getByRole('button',{name:'إرسال الاعتراض'}).click();
  await history.getByText(/تم تسجيل الاعتراض #/).waitFor();
  assert.equal(attempts,2);assert.equal(command.targetRef,'delivery-rating:'+id);
  assert.equal(command.originalDecision,'تقييم التوصيل #'+id+': 4/5');
  const readback=await captain.context.request.get(origin+'/captain/appeals');assert.ok(readback.ok());
  assert.ok((await readback.json()).items.some(a=>a.targetRef===command.targetRef&&a.originalDecision===command.originalDecision));
  console.log('PASS real synthetic delivery rating appeal, lost response replay, durable readback, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
