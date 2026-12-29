// Run against a fresh local --location-review-demo profile.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH;
if(!state||!axe)throw Error('Provide synthetic state and axe path');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+role+'.localhost:'+(process.env.BTHWANI_PORT||'60279');
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(response.ok()||response.status()===303);
 return {context,origin,headers:{Origin:origin,Referer:origin+'/'}};
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const merchant=await login(browser,'merchant'),operator=await login(browser,'operator');
  const stores=await (await merchant.context.request.get(merchant.origin+'/stores')).json();
  const id=stores.find(s=>s.name==='مخبز التجربة').id;
  const merchantUrl=merchant.origin+'/stores/'+id+'/discovery-location';
  const read=async()=>{const r=await merchant.context.request.get(merchantUrl);assert.equal(r.status(),200);return r.json()};
  const save=async(loc,latitude,longitude)=>{
   const r=await merchant.context.request.put(merchantUrl,{headers:merchant.headers,
    data:{profileRevision:loc.profileRevision,revision:loc.revision,latitude,longitude}});
   assert.equal(r.status(),200);return r.json();
  };
  let loc=await read();assert.equal(loc.latitude,15.3794);assert.equal(loc.pendingLatitude,15.36);
  const stale=loc.revision;
  assert.ok(!('reviews' in loc));
  const page=await operator.context.newPage();await page.goto(operator.origin);
  await page.getByRole('button',{name:'إدارة المتاجر',exact:false}).click({timeout:30000});
  await page.getByRole('button',{name:'اعتماد المتاجر',exact:false}).click();
  await page.getByRole('button',{name:'المتاجر المنشورة'}).click();
  await page.getByRole('row').filter({hasText:'مخبز التجربة'}).getByRole('button',{name:'مراجعة مظهر المتجر'}).click({timeout:30000});
  const reason=page.getByRole('textbox',{name:'سبب قرار مراجعة الموقع'});
  await reason.waitFor();assert.equal(await page.getByRole('button',{name:'رفض التعديل'}).isDisabled(),true);
  await page.addScriptTag({path:axe});
  assert.deepEqual(await page.evaluate(async()=> (await window.axe.run(document.querySelector('.ant-modal'),{
   runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
  await reason.fill('Synthetic point needs correction');
  await page.getByRole('button',{name:'رفض التعديل'}).click();
  await page.getByText('تم رفض التعديل وإبقاء الموقع المنشور الحالي.').waitFor();
  loc=await read();assert.equal(loc.latitude,15.3794);assert.equal(loc.pendingLatitude,null);
  const merchantPage=await merchant.context.newPage();await merchantPage.goto(merchant.origin);
  await merchantPage.getByRole('button',{name:'إعدادات المتجر'}).click({timeout:30000});
  await merchantPage.getByRole('button',{name:'إزالة الموقع المنشور'}).click({timeout:30000});
  await merchantPage.getByRole('button',{name:'تأكيد الإزالة'}).click();
  await merchantPage.getByText('أُزيل الموقع المنشور.').waitFor();
  loc=await read();assert.equal(loc.latitude,null);
  loc=await save(loc,15.37,44.22);assert.equal(loc.latitude,null);assert.equal(loc.pendingLatitude,15.37);
  const denied=await merchant.context.request.post(merchant.origin+'/operator/stores/'+id+'/discovery-location/review',{
   headers:merchant.headers,data:{revision:loc.revision,approve:true,reason:'Unauthorized'}});
  assert.ok([401,403,404].includes(denied.status()));
  await page.getByRole('button',{name:'تحديث الموقع المنشور'}).click();
  await reason.waitFor();await reason.fill('Synthetic point verified');
  let interrupted=false;
  await operator.context.route('**/operator/stores/*/discovery-location/review',async route=>{
   if(interrupted)return route.continue();
   interrupted=true;const response=await route.fetch();assert.equal(response.status(),200);return route.abort('failed');
  });
  await page.getByRole('button',{name:'اعتماد الموقع الجديد'}).click();
  await page.getByText('تم التحقق من تسجيل القرار.').waitFor({timeout:30000});
  loc=await read();assert.equal(loc.latitude,15.37);assert.equal(loc.pendingLatitude,null);
  const opUrl=operator.origin+'/operator/stores/'+id+'/discovery-location';
  const history=await (await operator.context.request.get(opUrl)).json();
  assert.equal(history.reviews.length,2);assert.equal(history.reviews[0].decision,'approved');
  assert.equal(history.reviews[1].beforeRevision,stale);
  const older=await (await operator.context.request.get(opUrl+'?beforeReviewRevision='+history.reviews[0].beforeRevision)).json();
  assert.equal(older.reviews.length,1);
  console.log('PASS location withdrawal, re-entry, authorization, review history, lost response, pagination and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
