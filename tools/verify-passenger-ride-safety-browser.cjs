// Exercise the customer safety journey with a synthetic ride and a lost response.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE;
const axe=process.env.BTHWANI_AXE_PATH;
const port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 try{
  const origin='http://customer.localhost:'+port;
  const [identifier,password]=fs.readFileSync(state+'/customer.txt','utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();
  let rideStatus='in_progress';
  const ride={id:987654321,customerPersonId:1,pickupAreaId:1,dropoffAreaId:2,revision:1,pickupAddress:'المنزل',dropoffAddress:'المتجر',vehicleClass:'economy',status:rideStatus,captainPersonId:2,fareMinor:null,fareCurrency:null,createdAt:'2026-12-30T10:00:00Z',updatedAt:'2026-12-30T10:00:00Z'};
  const support={id:987654320,rideId:ride.id,orderId:null,subject:'مساعدة السلامة',state:'open',createdAt:ride.createdAt,latestMessageId:10,resolution:null};
  let submitted,posts=0,recoveries=0,safetyCheckpointKey,lostItemCheckpointKey;
  await page.route('**/mobility/rides/history*',route=>route.fulfill({json:{active:rideStatus==='completed'?[]:[{...ride,status:rideStatus}],items:rideStatus==='completed'?[{...ride,status:rideStatus}]:[],more:false}}));
  await page.route('**/me/support/cases',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   submitted=route.request().postDataJSON();posts++;
   await route.abort('failed'); // The server committed, but the response was lost.
  });
  await page.route('**/me/support/ride-cases/requests/*',route=>{
   recoveries++;assert.equal(new URL(route.request().url()).pathname.split('/').at(-1),submitted.requestId);
   return route.fulfill({json:{...support,subject:submitted.subject}});
  });
  await page.route('**/me/support/cases/'+support.id,route=>route.fulfill({json:{
   case:{...support,subject:submitted.subject},items:[{id:10,role:'customer',body:submitted.body,createdAt:ride.createdAt}],more:false}}));
  await page.goto(origin+'/?rides=1',{waitUntil:'domcontentloaded'});
  await page.getByRole('button',{name:'مساعدة السلامة للرحلة'}).click({timeout:30000});
  await page.getByText('الرد غير فوري ولا يرسل خدمات الطوارئ.',{exact:false}).waitFor({timeout:30000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=> (await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  await page.getByLabel('وصف المشكلة').fill('أحتاج إلى مساعدة بخصوص الرحلة');
  await page.getByRole('button',{name:'إرسال الحالة'}).click();
  await page.getByText('لم يتأكد الإرسال. أعد محاولة الطلب نفسه.').waitFor({timeout:30000});
  safetyCheckpointKey=await page.evaluate(()=>Object.keys(localStorage).find(key=>key.startsWith('bthwani.ride-safety.v1.')));
  await page.reload({waitUntil:'domcontentloaded'});
  await page.getByText('عُثر على حالة دعم الرحلة المسجلة.').waitFor({timeout:30000});
  await page.getByText('أحتاج إلى مساعدة بخصوص الرحلة').waitFor({timeout:30000});
  rideStatus='completed';
  await page.goto(origin+'/?rides=1',{waitUntil:'domcontentloaded'});
  await page.getByRole('button',{name:'الإبلاغ عن غرض مفقود'}).click({timeout:30000});
  assert.equal(await page.getByLabel('عنوان المشكلة').inputValue(),`غرض مفقود في الرحلة #${ride.id}`);
  await page.getByLabel('وصف المشكلة').fill('حقيبة صغيرة بقيت في المركبة');
  await page.getByRole('button',{name:'إرسال الحالة'}).click();
  await page.getByText('لم يتأكد الإرسال. أعد محاولة الطلب نفسه.').waitFor({timeout:30000});
  lostItemCheckpointKey=await page.evaluate(()=>Object.keys(localStorage).find(key=>key.startsWith('bthwani.ride-case.v1.')));
  await page.reload({waitUntil:'domcontentloaded'});
  await page.getByText('عُثر على حالة دعم الرحلة المسجلة.').waitFor({timeout:30000});
  await page.getByText('حقيبة صغيرة بقيت في المركبة').waitFor({timeout:30000});
  assert.equal(posts,2);assert.ok(recoveries>=2);assert.ok(safetyCheckpointKey);assert.ok(lostItemCheckpointKey);assert.notEqual(safetyCheckpointKey,lostItemCheckpointKey);
  console.log('PASS passenger safety and lost-item navigation, RTL/axe and lost-response recovery');
 }finally{await context.close();await browser.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
