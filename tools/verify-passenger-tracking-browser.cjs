// Run against --ride-tracking-demo. Bearer tokens remain out of logs.
const assert=require('node:assert/strict');
const {isDeepStrictEqual}=require('node:util');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
const origin='http://customer.localhost:'+port;
async function login(context){
 const [identifier,password]=fs.readFileSync(path.join(state,'customer.txt'),'utf8').trim().split('\n');
 const flow=await(await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const r=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(r.ok()||r.status()===303);
}
async function audit(page,selector){
 await page.addScriptTag({path:axe});
 const violations=await page.evaluate(async selector=>(await window.axe.run(document.querySelector(selector),{
  runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id),selector);
 assert.deepEqual(violations,[]);
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const owner=await browser.newContext({locale:'ar',viewport:{width:1400,height:1000}});
  await login(owner);
  const page=await owner.newPage();
  await page.goto(origin+'/?rides=1');
  const panel=page.getByTestId('tracking-share');
  await panel.getByRole('button',{name:'مراجعة المشاركة'}).click({timeout:60000});
  await panel.getByText('الانطلاق المخطط · نقطة انطلاق التتبع').waitFor();
  await panel.getByText('الوجهة المخططة · وجهة التتبع').waitFor();
  await audit(page,'[data-testid="tracking-share"]');
  let writes=0,first,second;
  await owner.route('**/me/passenger-ride-tracking/**',async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   writes++;
   if(writes===1){
    first=route.request().postDataJSON();
    const r=await route.fetch();assert.equal(r.status(),200);
    return route.abort('failed');
   }
   if(writes===2)second=route.request().postDataJSON();
   return route.continue();
  });
  await panel.getByRole('button',{name:'الموافقة وإنشاء الرابط'}).click();
  await panel.getByRole('button',{name:'إعادة محاولة الإجراء نفسه'}).click();
  await panel.getByRole('button',{name:'مشاركة الرابط'}).waitFor();
  assert.equal(writes,2);
  assert.ok(isDeepStrictEqual(second,first),'Retry must retain the original command');
  const recipient=await browser.newContext({locale:'ar'});
  const publicPage=await recipient.newPage(),urls=[];
  await publicPage.clock.install({time:new Date('2099-01-01T00:00:00Z')});
  publicPage.on('request',r=>urls.push(r.url()));
  await publicPage.goto(origin+'/?rideTracking=1#'+first.token);
  await publicPage.getByText('الرحلة جارية',{exact:true}).waitFor({timeout:60000});
  await publicPage.getByText('الانطلاق المخطط · نقطة انطلاق التتبع').waitFor();
  assert.ok(urls.every(url=>!url.includes(first.token)));
  await audit(publicPage,'[role="main"]');
  await panel.getByRole('button',{name:'إلغاء الرابط'}).click();
  await panel.getByText('أُلغي رابط المشاركة.').waitFor();
  await publicPage.getByRole('button',{name:'تحديث الحالة'}).click();
  await publicPage.getByText('الرابط غير صالح أو انتهت صلاحيته أو أُلغي.',{exact:false}).waitFor();
  assert.equal(await publicPage.getByText('الرحلة جارية',{exact:true}).count(),0);
  console.log('PASS passenger consent, real API, lost-response replay, anonymous projection, revocation, RTL/axe');
 }finally{await browser.close()}
})().catch(()=>{console.error('Passenger tracking browser verification failed');process.exitCode=1});
