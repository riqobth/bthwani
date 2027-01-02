// Run on --store-ownership-demo. Verify a one-screen Operator ownership change
// and receipt recovery after the server commits but the browser loses its response.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {chromium} = require(process.env.BTHWANI_PLAYWRIGHT_MODULE ||
  path.join(process.cwd(), '.git/bthwani-browser-tools/node_modules/playwright-core'));
const state = process.env.BTHWANI_SYNTHETIC_STATE;
const axe = process.env.BTHWANI_AXE_PATH;
const port = process.env.BTHWANI_PORT || '60279';
if (!state || !axe || !/^\d+$/.test(port)) throw Error('Provide synthetic state, axe path and local port');

async function login(browser, role, host = role) {
  const context = await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const origin = `http://${host}.localhost:${port}`;
  const [identifier,password] = fs.readFileSync(path.join(state,`${role}.txt`),'utf8').trim().split('\n');
  const flow = await (await context.request.get(`${origin}/self-service/login/browser`,{headers:{Accept:'application/json'}})).json();
  const csrf_token = flow.ui.nodes.find(n => n.attributes.name === 'csrf_token').attributes.value;
  const response = await context.request.post(`${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,{
    headers:{Accept:'application/json',Origin:origin,Referer:`${origin}/`},
    data:{method:'password',identifier,password,csrf_token},maxRedirects:0,
  });
  assert.ok(response.ok() || response.status()===303,`Synthetic login failed for ${role}`);
  const me=await context.request.get(`${origin}/me`);assert.equal(me.status(),200);
  const scope=me.headers()['x-merchant-context'];assert.match(scope||'',/^[a-f0-9]{64}$/);
  return {context,origin,headers:{Origin:origin,Referer:`${origin}/`,'X-Merchant-Context':scope},profile:await me.json()};
}
async function get(who,url){const r=await who.context.request.get(who.origin+url,{headers:who.headers});assert.equal(r.status(),200,url);return r.json()}
async function accessibility(page){
  await page.addScriptTag({path:axe});
  const violations=await page.locator('.ant-modal').evaluate(async el=>(await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>({id:v.id,targets:v.nodes.map(n=>n.target)})));
  assert.deepEqual(violations,[]);
}
async function effortMeter(context){
  const counts={clicks:0,entries:0,navigations:0};
  await context.exposeBinding('recordTransferEffort',(_,kind)=>{if(kind in counts)counts[kind]++});
  await context.addInitScript(()=>{
    document.addEventListener('click',()=>void window.recordTransferEffort('clicks'),true);
    document.addEventListener('input',()=>void window.recordTransferEffort('entries'),true);
  });
  context.on('page',page=>page.on('framenavigated',frame=>{if(frame===page.mainFrame())counts.navigations++}));
  return ()=>({...counts});
}

(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const operator=await login(browser,'operator');
  let owner=await login(browser,'merchant');let recipient=await login(browser,'customer','merchant');
  assert.equal(recipient.profile.merchantState,'active','Seed --store-ownership-demo first');
  let stores=await get(owner,'/me/store-workspaces');
  if(!stores.some(s=>s.name==='مخبز التجربة'&&s.access==='owner')){[owner,recipient]=[recipient,owner];stores=await get(owner,'/me/store-workspaces')}
  const store=stores.find(s=>s.name==='مخبز التجربة'&&s.access==='owner');assert.ok(store,'Synthetic bakery must have an owner');
  const merchants=await get(operator,'/operator/merchants');
  const target=merchants.find(m=>m.personId===recipient.profile.personId&&m.state==='active');assert.ok(target,'Synthetic recipient merchant missing');
  const base=`/operator/stores/${store.storeId}/ownership-transfer`;
  const beforeStatus=await get(operator,base);const obligations=await get(operator,`${base}/obligations`);
  assert.equal(obligations.revision,beforeStatus.revision);
  const snapshot=JSON.parse(obligations.obligationsSnapshot);
  for(const field of ['orders','cashCustody','unpaidInvoices'])assert.ok(Array.isArray(snapshot[field]),`Missing ${field}`);
  const measure=await effortMeter(operator.context);const page=await operator.context.newPage();
  await page.goto(operator.origin,{waitUntil:'domcontentloaded',timeout:120000});
  await page.getByRole('button',{name:'إدارة المتاجر',exact:false}).click({timeout:60000});
  await page.getByRole('button',{name:'اعتماد المتاجر',exact:false}).click();
  await page.getByRole('button',{name:'المتاجر المنشورة',exact:true}).click({timeout:30000});
  const row=page.getByRole('row').filter({has:page.getByRole('cell',{name:String(store.storeId),exact:true})});
  const before=measure();
  const unauthorized=await owner.context.request.post(owner.origin+base,{headers:owner.headers,data:{requestId:'00000000-0000-4000-8000-000000000001',revision:beforeStatus.revision,fromMerchantId:beforeStatus.ownerMerchantId,toMerchantId:target.id,operatorConfirmed:true,obligationsSnapshot:obligations.obligationsSnapshot,reason:'محاولة غير مخولة'}});
  assert.ok([401,403].includes(unauthorized.status()),'Only an Operator may change Store ownership');
  await row.getByRole('button',{name:'نقل الملكية',exact:true}).click({timeout:60000});
  const modal=page.getByRole('dialog');
  await modal.getByLabel('حساب المالك الجديد').fill(String(target.id));
  await modal.getByLabel('سبب التغيير').fill('نقل ملكية تجريبي محلي');
  await modal.getByRole('checkbox',{name:'أؤكد أنني تحققت من الطرفين وموافقتهما وراجعت الالتزامات المعروضة.'}).check();
  assert.equal(await modal.evaluate(el=>getComputedStyle(el).direction==='rtl'||!!el.closest('[dir="rtl"]')),true,'Operator transfer must render RTL');
  await accessibility(page);
  let resolveCommit;const committed=new Promise(resolve=>{resolveCommit=resolve});
  await page.route(`**${base}`,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   const response=await route.fetch();
   assert.equal(response.status(),200,await response.text());
   await route.abort('failed');resolveCommit(true);
  });
  await modal.getByRole('button',{name:'حفظ المالك الجديد',exact:true}).click();
  await modal.getByRole('button',{name:'استعادة النتيجة',exact:true}).waitFor({timeout:30000});
  await committed;
  await modal.getByRole('button',{name:'استعادة النتيجة',exact:true}).click();
  await modal.getByText(/تم تغيير المالك/).waitFor({timeout:30000});
  const after=await get(operator,base);assert.equal(after.ownerMerchantId,target.id);
  const receipt=await get(operator,`${base}/${after.lastReceipt.requestId}`);assert.deepEqual(receipt,after.lastReceipt);
  assert.equal(receipt.operatorConfirmed,true);assert.equal(receipt.obligationsSnapshot,obligations.obligationsSnapshot);
  const oldWorkspaces=await get(owner,'/me/store-workspaces');const newWorkspaces=await get(recipient,'/me/store-workspaces');
  assert.ok(!oldWorkspaces.some(s=>s.storeId===store.storeId&&s.access==='owner'));
  assert.ok(newWorkspaces.some(s=>s.storeId===store.storeId&&s.access==='owner'));
  const denied=await owner.context.request.get(`${owner.origin}/stores/${store.storeId}/preparation-estimate`,{headers:owner.headers});
  assert.ok([401,403,404].includes(denied.status()),'Former owner access must be denied');
  const merchantPage=await owner.context.newPage();await merchantPage.goto(owner.origin,{waitUntil:'domcontentloaded',timeout:120000});
  assert.equal(await merchantPage.getByRole('button',{name:'مقترحات نقل الملكية',exact:true}).count(),0);
  const afterEffort=measure();
  console.log('PASS direct Operator transfer, no Merchant proposal entry, durable receipt recovery, access changes, RTL and axe',JSON.stringify({clicks:afterEffort.clicks-before.clicks,entries:afterEffort.entries-before.entries,navigations:afterEffort.navigations-before.navigations}));
 }finally{await browser.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
