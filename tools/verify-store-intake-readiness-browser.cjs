// Run against a fresh synthetic --readiness-demo profile.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {randomUUID}=require('node:crypto');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe)throw Error('Provide synthetic state and axe path');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+role+'.localhost:'+port;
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
  const stores=await merchant.context.request.get(merchant.origin+'/stores',{headers:{Accept:'application/json'}});
  const scope=stores.headers()['x-merchant-context'],list=await stores.json();
  const id=list.find(s=>s.name==='مخبز التجربة').id;
  const mh={...merchant.headers,'X-Merchant-Context':scope};
  const read=()=>merchant.context.request.get(merchant.origin+'/stores/'+id+'/intake-readiness',{headers:mh});
  const initial=await (await read()).json();
  assert.equal(initial.contactOnly,true);assert.equal(initial.orderable,false);
  assert.equal(initial.marketplace,true);
  assert.equal((await merchant.context.request.get(merchant.origin+'/stores/999999/intake-readiness',{headers:mh})).status(),403);
  const page=await merchant.context.newPage();await page.goto(merchant.origin);
  await page.getByText('منشور · للتواصل فقط').waitFor({timeout:60000});
  await page.getByText(/إعدادات الطلب اختيارية/).waitFor();
  await page.addScriptTag({path:axe});
  assert.deepEqual(await page.evaluate(async()=> (await window.axe.run(document.querySelector('[data-testid=merchant-intake-status]'),
   {runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  const contact=await (await merchant.context.request.get(merchant.origin+'/stores/'+id+'/business-contact',{headers:mh})).json();
  const updated=await merchant.context.request.put(merchant.origin+'/stores/'+id+'/business-contact',{headers:mh,
   data:{requestId:randomUUID(),revision:contact.revision,contactOnly:false,phone:contact.phone,whatsapp:contact.whatsapp}});
  assert.equal(updated.status(),200);
  const opUrl=operator.origin+'/operator/stores/'+id+'/order-intake';
  const suspension=await (await operator.context.request.get(opUrl,{headers:operator.headers})).json();
  const suspended=await operator.context.request.put(opUrl,{headers:operator.headers,
   data:{requestId:randomUUID(),revision:suspension.revision,state:'suspended',reason:'Synthetic review'}});
  assert.equal(suspended.status(),200);
  await page.reload();
  await page.getByText(/أوقف المشغّل استقبال طلبات المتجر/).first().waitFor({timeout:60000});
  assert.equal((await (await read()).json()).orderable,false);
  const current=await suspended.json();
  const resumed=await operator.context.request.put(opUrl,{headers:operator.headers,
   data:{requestId:randomUUID(),revision:current.revision,state:'active',reason:'Synthetic review complete'}});
  assert.equal(resumed.status(),200);
  let failures=0;
  await merchant.context.route('**/stores/*/intake-readiness',async route=>{
   if(failures++===0)return route.fulfill({status:503,contentType:'application/json',body:'{}'});
   return route.continue();
  });
  await page.reload();
  await page.getByText(/تعذر التحقق من جاهزية العروض/).waitFor({timeout:60000});
  await page.getByRole('button',{name:'تحديث حالة الاستقبال'}).click();
  await page.getByText(/تعذر التحقق من جاهزية العروض/).waitFor({state:'hidden',timeout:30000});
  const final=await (await read()).json();assert.equal(final.suspended,false);assert.equal(final.contactOnly,false);
  assert.equal(final.marketplace,true);
  console.log('PASS contact-only, marketplace, suspension, authorization, failed read/retry, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
