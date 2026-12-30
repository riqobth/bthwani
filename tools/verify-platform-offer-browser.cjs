// Local synthetic profile only. Creates and revokes a uniquely named offer.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe)throw Error('Provide synthetic state and axe path');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+role+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await(await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const result=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(result.ok()||result.status()===303);
 const me=await context.request.get(origin+'/me');assert.equal(me.status(),200);
 const scope=me.headers()['x-merchant-context'];assert.match(scope||'',/^[a-f0-9]{64}$/);
 return {context,origin,headers:{Origin:origin,'X-Merchant-Context':scope},page:await context.newPage()};
}
async function audit(page,element){
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await page.addScriptTag({path:axe});
 const errors=await element.evaluate(async el=>(await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
 assert.deepEqual(errors,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 let operator,store,version;
 try{
  operator=await login(browser,'operator');const merchant=await login(browser,'merchant');
  const stores=await(await operator.context.request.get(operator.origin+'/operator/published-stores',{headers:operator.headers})).json();
  for(const s of stores){
   const r=await merchant.context.request.get(merchant.origin+'/stores/'+s.id+'/platform-offers',{headers:merchant.headers});
   if(r.status()===200){store=s;break}
  }
  assert.ok(store,'Synthetic Merchant must own a published Store');
  const code='PF'+Date.now().toString(36).toUpperCase(),op=operator.page;
  await op.goto(operator.origin+'/#/marketing-campaigns');
  const panel=op.locator('.ant-card').filter({has:op.getByText('عروض الطلب الأول بتمويل المنصة',{exact:true})}).first();
  await panel.waitFor({timeout:60000});
  await panel.getByRole('combobox',{name:'المتجر'}).click();
  await op.getByText(store.name,{exact:true}).last().click();
  await panel.getByLabel('اسم العرض').fill('عرض منصة تجريبي');
  await panel.getByLabel('رمز العرض').fill(code);
  await panel.getByLabel('قيمة الخصم').fill('10');
  await panel.getByLabel('الميزانية بالوحدة الصغرى').fill('100');
  const localDate=d=>new Date(d.getTime()-d.getTimezoneOffset()*60000).toISOString().slice(0,16);
  await panel.getByLabel('بداية العرض').fill(localDate(new Date(Date.now()-60000)));
  await panel.getByLabel('نهاية العرض').fill(localDate(new Date(Date.now()+86400000)));
  await audit(op,panel);
  await panel.getByRole('button',{name:'مراجعة المقترح'}).click();
  const posted=op.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname.endsWith('/platform-offers'));
  await panel.getByRole('button',{name:'تأكيد',exact:true}).click();
  const response=await posted;assert.equal(response.status(),200);version=(await response.json()).versionId;
  await panel.getByText(code,{exact:false}).waitFor();
  const mp=merchant.page;await mp.goto(merchant.origin+'/?section=promotions');
  await mp.getByRole('button',{name:'تمويل المنصة'}).click({timeout:60000});
  await mp.getByText(code,{exact:false}).waitFor({timeout:60000});
  await audit(mp,mp.getByText('عروض تموّلها المنصة',{exact:true}).locator('..'));
  await mp.getByRole('button',{name:'مراجعة الموافقة'}).click();
  const consent=mp.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname.endsWith('/consent'));
  await mp.getByRole('button',{name:'تأكيد الموافقة'}).click();assert.equal((await consent).status(),200);
  await panel.getByRole('button',{name:'تحديث',exact:true}).first().count();
  await op.reload();
  await panel.getByRole('combobox',{name:'المتجر'}).click();await op.getByText(store.name,{exact:true}).last().click();
  await panel.getByRole('button',{name:'مراجعة التفعيل'}).click({timeout:60000});
  const activated=op.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname.endsWith('/action'));
  await panel.getByRole('button',{name:'تأكيد',exact:true}).click();assert.equal((await activated).status(),200);
  await panel.getByRole('button',{name:'مراجعة الإلغاء'}).click();
  const revoked=op.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname.endsWith('/action'));
  await panel.getByRole('button',{name:'تأكيد',exact:true}).click();assert.equal((await revoked).status(),200);
  version=undefined;
  console.log('PASS platform proposal, owner consent, activation, revocation, Arabic RTL and axe');
 }finally{
  if(version&&operator){
   await operator.context.request.post(operator.origin+'/operator/platform-offers/'+version+'/action',{
    headers:operator.headers,data:{requestId:require('node:crypto').randomUUID(),enable:false}}).catch(()=>{});
  }
  await browser.close();
 }
})().catch(e=>{console.error(e.stack);process.exitCode=1});
