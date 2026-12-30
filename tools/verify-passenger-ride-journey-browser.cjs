// Verify the immediate passenger journey against the route-pinned ride from --fare-demo.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const {randomUUID}=require('node:crypto');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
let stage='login';
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+role+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await(await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(response.ok()||response.status()===303);
 return {context,origin,page:await context.newPage()};
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const customer=await login(browser,'customer');
  const areas=await customer.context.request.get(customer.origin+'/public/service-areas');
  assert.equal(areas.status(),200);
  const [area]=await areas.json();
  assert.ok(area?.serviceAreaId,'Prepare the local fare demo first');
  const stop=process.env.BTHWANI_STOP==='1'?{areaId:area.serviceAreaId,address:'وقفة اختبار الراكب',
   accessNote:'البوابة الثانية',latitude:15.005,longitude:44.02}:undefined;
  const request={requestId:randomUUID(),pickupAreaId:area.serviceAreaId,
    pickupAddress:'نقطة اختبار رحلة الراكب',pickupLatitude:15,pickupLongitude:44,
    dropoffAreaId:area.serviceAreaId,dropoffAddress:'وجهة اختبار رحلة الراكب',
    dropoffLatitude:15.01,dropoffLongitude:44.01,vehicleClass:'economy',intermediateStop:stop};
  const created=await customer.context.request.post(customer.origin+'/mobility/rides',{
   headers:{Origin:customer.origin},data:request});
  assert.equal(created.status(),201);
  const id=String((await created.json()).id);
  if(stop){
   stage='Stop request recovery';
   const replay=await customer.context.request.post(customer.origin+'/mobility/rides',{headers:{Origin:customer.origin},data:request});
   assert.ok(replay.ok());
   assert.equal(String((await replay.json()).id),id);
   const conflict=await customer.context.request.post(customer.origin+'/mobility/rides',{
    headers:{Origin:customer.origin},data:{...request,intermediateStop:{...stop,address:'وقفة مختلفة'}}});
   assert.equal(conflict.status(),409);
  }
  await customer.page.goto(customer.origin+'/?rides=1');
  const row=customer.page.getByTestId('customer-ride-'+id);
  await row.waitFor({timeout:60000});
  stage='automatic acceptance form';
  let failRefresh=false;
  await customer.page.route(`**/mobility/ride-offers/${id}/auto`,async route=>{
   const response=await route.fetch();
   if(response.ok())failRefresh=true;
   await route.fulfill({response});
  });
  await customer.page.route(`**/mobility/ride-offers/${id}/basis`,route=>{
   if(failRefresh){failRefresh=false;return route.abort('failed');}
   return route.continue();
  });
  await row.getByRole('button',{name:'إعداد القبول التلقائي'}).click();
  await row.getByLabel('سقف القبول التلقائي بالريال اليمني').fill('1000');
  await row.getByRole('button',{name:'تفعيل القبول التلقائي'}).click();
  stage='automatic acceptance recovery';
  await row.getByText('حُفظ إعداد القبول التلقائي.',{exact:false}).waitFor({timeout:30000});
  await row.getByRole('button',{name:'إيقاف القبول التلقائي'}).click();
  stage='automatic acceptance disabled';
  await row.getByRole('button',{name:'إعداد القبول التلقائي'}).waitFor({timeout:30000});
  await customer.page.unrouteAll({behavior:'wait'});
  const captain=await login(browser,'captain');
  stage='Captain offer';
  await captain.page.goto(captain.origin+'/');
  await captain.page.getByRole('button',{name:'الرحلات',exact:true}).click({timeout:60000});
  const offer=captain.page.getByTestId('captain-ride-'+id);
  if(stop){
   await offer.getByText('وقفة وسيطة في:',{exact:false}).waitFor({timeout:60000});
   assert.equal(await offer.getByText(stop.address,{exact:false}).count(),0,'Unassigned Captain must not see the stop address');
  }
  await offer.getByRole('button',{name:'إرسال عرض الأجرة'}).click({timeout:60000});
  if(stop)assert.equal(await offer.getByText(stop.address,{exact:false}).count(),0,'Unassigned Captain must not see the stop');
  await offer.getByText('ينتهي',{exact:false}).waitFor({timeout:30000});
  await row.getByText('الأجرة التقديرية',{exact:true}).waitFor({timeout:30000});
  stage='Customer basis';
  await row.getByText('أجرة بداية:',{exact:false}).waitFor();
  await row.getByText('هذا أساس تقديري للمقارنة.',{exact:false}).waitFor();
  await customer.page.addScriptTag({path:axe});
  const violations=await customer.page.evaluate(async id=>(await window.axe.run(document.querySelector('[data-testid="customer-ride-'+id+'"]'),{
   runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id),id);
  assert.deepEqual(violations,[]);
  assert.equal(await customer.page.locator('html').getAttribute('dir'),'rtl');
  stage='Customer selection';
  const selectionResponse=customer.page.waitForResponse(r=>new URL(r.url()).pathname===`/mobility/ride-offers/${id}/select`&&r.request().method()==='POST');
  await row.getByRole('button',{name:'اختيار هذا العرض'}).click();
  const selected=await selectionResponse;
  assert.equal(selected.status(),200);
  const agreement=await selected.json();
  assert.equal(agreement.status,'assigned');
  assert.equal(agreement.fareApproved,true);
  assert.ok(agreement.fareMinor>0);
  if(stop)assert.deepEqual(agreement.intermediateStop,stop);
  await row.getByText('تم قبول الرحلة',{exact:true}).waitFor({timeout:30000});
  const displayedFare=(await row.getByText(/^الأجرة:/).textContent()).replace('الأجرة:','').trim();
  if(stop){
   stage='Assigned stop and consent';
   await row.getByText('وقفة وسيطة: '+stop.address).waitFor();
   await offer.getByText('وقفة وسيطة: '+stop.address).waitFor({timeout:30000});
  }
  {
   stage='Tracking consent and revocation';
   await row.getByRole('button',{name:'مساعدة السلامة للرحلة'}).waitFor();
   const share=row.getByTestId('tracking-share');
   await share.getByRole('button',{name:'مراجعة المشاركة'}).click();
   if(stop)await share.getByText('الوقفة الوسيطة · '+stop.address).waitFor();
   let token;
   await customer.page.route(`**/me/passenger-ride-tracking/${id}`,async route=>{
    if(route.request().method()==='PUT')token=route.request().postDataJSON().token;
    return route.continue();
   });
   await share.getByRole('button',{name:'الموافقة وإنشاء الرابط'}).click();
   await share.getByRole('button',{name:'مشاركة الرابط'}).waitFor({timeout:30000});
   assert.ok(token);
   const visitor=await browser.newContext({locale:'ar'});
   try{
    const publicPage=await visitor.newPage();
    await publicPage.goto(customer.origin+'/?rideTracking=1#'+token);
    if(stop)await publicPage.getByText('الوقفة الوسيطة · '+stop.address).waitFor({timeout:30000});
    else await publicPage.getByText('الانطلاق المخطط · نقطة اختبار رحلة الراكب').waitFor({timeout:30000});
    await share.getByRole('button',{name:'إلغاء الرابط'}).click();
    await share.getByText('أُلغي رابط المشاركة.').waitFor();
    await publicPage.getByRole('button',{name:'تحديث الحالة'}).click();
    await publicPage.getByText('الرابط غير صالح أو انتهت صلاحيته أو أُلغي.',{exact:false}).waitFor();
   }finally{await visitor.close()}
   await customer.page.unrouteAll({behavior:'wait'});
  }

  for(const [action,label,status] of [
   ['arrive','وصلت لنقطة الانطلاق','arrived'],
   ['start','بدء الرحلة','in_progress'],
   ['complete','إكمال الرحلة','completed'],
  ]){
   stage=action;
   const response=captain.page.waitForResponse(r=>new URL(r.url()).pathname===`/captain/rides/${id}/transition`&&r.request().method()==='POST');
   await offer.getByRole('button',{name:label,exact:true}).click({timeout:30000});
   const result=await response;
   assert.equal(result.status(),200);
   const ride=await result.json();
   assert.equal(ride.status,status);
   assert.equal(ride.fareMinor,agreement.fareMinor);
   assert.equal(ride.fareCurrency,agreement.fareCurrency);
   assert.equal(ride.pickupAddress,agreement.pickupAddress);
   assert.equal(ride.dropoffAddress,agreement.dropoffAddress);
   if(stop)assert.deepEqual(ride.intermediateStop,stop);
  }
  stage='Customer receipt';
  await row.getByText('إيصال الرحلة',{exact:true}).waitFor({timeout:45000});
  const receipt=await row.getByText('الأجرة النهائية:',{exact:false}).textContent();
  assert.ok(receipt.includes(displayedFare),'Receipt must show the accepted fare');
  await row.getByText('لا يثبت هذا الإيصال تحصيل الدفع.',{exact:true}).waitFor();
  stage='Optional passenger tip';
  await row.getByRole('button',{name:'إكرامية الكابتن'}).click();
  const tipAmount=row.getByLabel('مبلغ الإكرامية (YER)');
  await tipAmount.waitFor();
  assert.equal(await tipAmount.inputValue(),'','A tip must have no preselected amount');
  await tipAmount.fill('1.00');
  const tipPath=`/me/captain-tips/ride/${id}`;
  let tipWrites=0;
  await customer.page.route(`**${tipPath}`,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   tipWrites++;
   const response=await route.fetch();
   assert.equal(response.status(),200);
   // The transfer succeeded, but the browser never received its response.
   await route.abort('failed');
  });
  await row.getByRole('button',{name:/تأكيد إكرامية/}).click();
  await row.getByText('تأكد تسجيل الإكرامية.').waitFor({timeout:30000});
  await row.getByText('الإكرامية المسجلة:',{exact:false}).waitFor();
  assert.equal(tipWrites,1,'Recovery must not submit a second transfer');
  const tipReceipt=await customer.context.request.get(customer.origin+tipPath);
  assert.equal(tipReceipt.status(),200);
  const tip=await tipReceipt.json();
  assert.equal(tip.tip.amountMinor,100);
  assert.equal(tip.currency,'YER');
  const tipViolations=await customer.page.evaluate(async id=>(await window.axe.run(document.querySelector('[data-testid="customer-ride-'+id+'"]'),{
   runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id),id);
  assert.deepEqual(tipViolations,[]);
  await customer.page.unrouteAll({behavior:'wait'});
  stage='Passenger rating and Captain appeal';
  await row.getByText('قيّم الرحلة من 1 إلى 5').waitFor();
  await row.getByRole('button',{name:'4',exact:true}).click();
  await row.getByRole('button',{name:'تأكيد تقييم 4 من 5'}).click();
  await row.getByText('تقييم الرحلة: 4 من 5').waitFor({timeout:30000});
  await captain.page.goto(captain.origin+'/');
  await captain.page.getByRole('button',{name:'الرحلات',exact:true}).click({timeout:60000});
  await offer.getByRole('button',{name:'الاعتراض على التقييم'}).click({timeout:30000});
  await offer.getByLabel('سبب الاعتراض').fill('أطلب مراجعة تقييم الرحلة التجريبي');
  let appealAttempts=0,appealCommand;
  await captain.page.route('**/captain/appeals',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   appealAttempts++;
   if(appealAttempts===1){
    appealCommand=route.request().postDataJSON();
    const response=await route.fetch();
    assert.equal(response.status(),200);
    return route.abort('failed');
   }
   assert.deepEqual(route.request().postDataJSON(),appealCommand);
   return route.continue();
  });
  await offer.getByRole('button',{name:'إرسال الاعتراض'}).click();
  await offer.getByText('لم نتأكد من نتيجة الإرسال. أعد المحاولة بالبيانات نفسها.').waitFor({timeout:30000});
  await offer.getByRole('button',{name:'إرسال الاعتراض'}).click();
  await offer.getByText(/تم تسجيل الاعتراض #/).waitFor({timeout:30000});
  assert.equal(appealAttempts,2);
  assert.equal(appealCommand.targetRef,'ride-rating:'+id);
  assert.equal(appealCommand.originalDecision,'تقييم الرحلة #'+id+': 4/5');
  const appealList=await captain.context.request.get(captain.origin+'/captain/appeals');
  assert.ok(appealList.ok());
  assert.ok((await appealList.json()).items.some(a=>a.targetRef===appealCommand.targetRef&&a.originalDecision===appealCommand.originalDecision));
  await captain.page.unrouteAll({behavior:'wait'});
  stage='Operator completion';
  const operator=await login(browser,'operator');
  await operator.page.goto(operator.origin+'/#/mobility');
  const operatorRow=operator.page.locator('tr').filter({has:operator.page.getByText('#'+id,{exact:true})});
  await operatorRow.getByText('مكتملة',{exact:true}).waitFor({timeout:30000});
  await operatorRow.getByText(displayedFare,{exact:true}).waitFor();
  if(stop)await operatorRow.getByText('الوقفة الوسيطة: '+stop.address).waitFor();
  assert.equal(await operator.page.locator('html').getAttribute('dir'),'rtl');
  await operator.page.addScriptTag({path:axe});
  const operatorViolations=await operator.page.evaluate(async()=>(await window.axe.run(document,{
   runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(operatorViolations,[]);
  stage='Cancellation recovery';
  const next=await customer.context.request.post(customer.origin+'/mobility/rides',{
   headers:{Origin:customer.origin},data:{...request,requestId:randomUUID()}});
  assert.equal(next.status(),201);
  const nextId=String((await next.json()).id);
  await customer.page.reload();
  const nextRow=customer.page.getByTestId('customer-ride-'+nextId);
  await nextRow.getByRole('button',{name:'إلغاء الرحلة',exact:true}).click({timeout:45000});
  await nextRow.getByText('لن تُضاف رسوم إلغاء تلقائية.').waitFor();
  let cancellations=0,cancelled;
  await customer.page.route(`**/mobility/rides/${nextId}/cancel`,async route=>{
   cancellations++;
   const response=await route.fetch();
   assert.equal(response.status(),200);
   cancelled=await response.json();
   await route.abort('failed');
  });
  await nextRow.getByRole('button',{name:'تأكيد إلغاء الرحلة'}).click();
  await customer.page.getByText('تم إلغاء الرحلة #'+nextId+'.',{exact:true}).waitFor({timeout:30000});
  assert.equal(cancellations,1);
  assert.equal(cancelled.id,Number(nextId));
  assert.equal(cancelled.status,'cancelled');
  assert.equal(cancelled.fareMinor,null);
  await customer.page.unrouteAll({behavior:'wait'});
  console.log('PASS passenger offer, arrival, start, completion, receipt, optional tip recovery and Operator readback, RTL/axe');
  if(stop)console.log('PASS intermediate stop replay, privacy, assigned route readback, tracking consent and revocation');
 }finally{await browser.close()}
})().catch(error=>{console.error('Passenger journey browser verification failed at '+stage+': '+error.name+' '+String(error.message).split('\n')[0]);process.exitCode=1});
