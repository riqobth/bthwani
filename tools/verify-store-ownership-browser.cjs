// Run on --store-ownership-demo. Transfers the synthetic bakery and drops the
// successful final response to exercise receipt recovery.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {randomUUID} = require('node:crypto');
const {chromium} = require(process.env.BTHWANI_PLAYWRIGHT_MODULE ||
  path.join(process.cwd(), '.git/bthwani-browser-tools/node_modules/playwright-core'));
const state = process.env.BTHWANI_SYNTHETIC_STATE;
const axe = process.env.BTHWANI_AXE_PATH;
const port = process.env.BTHWANI_PORT || '60279';
if (!state || !axe || !/^\d+$/.test(port)) throw Error('Provide synthetic state, axe path and local port');

async function login(browser, role, host = role) {
  const context = await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const origin = 'http://' + host + '.localhost:' + port;
  const [identifier,password] = fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
  const flow = await (await context.request.get(origin+'/self-service/login/browser',
    {headers:{Accept:'application/json'}})).json();
  const csrf_token = flow.ui.nodes.find(n => n.attributes.name === 'csrf_token').attributes.value;
  const response = await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id), {
    headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},
    data:{method:'password',identifier,password,csrf_token}, maxRedirects:0,
  });
  assert.ok(response.ok() || response.status() === 303, 'Synthetic login failed for '+role);
  const me = await context.request.get(origin+'/me');
  assert.equal(me.status(),200);
  const scope = me.headers()['x-merchant-context'];
  assert.match(scope || '', /^[a-f0-9]{64}$/);
  return {context,origin,headers:{Origin:origin,Referer:origin+'/','X-Merchant-Context':scope},
    profile:await me.json()};
}
async function get(who, url) {
  const r = await who.context.request.get(who.origin+url,{headers:who.headers});
  assert.equal(r.status(),200,url);
  return r.json();
}
async function accessibility(page, selector, operator = false) {
  const element = typeof selector === 'string' ? page.locator(selector).first() : selector;
  await element.waitFor({state:'visible'});
  assert.equal(await element.evaluate(el => getComputedStyle(el).direction === 'rtl' ||
    !!el.closest('[dir="rtl"]')),true,'RTL required');
  if (!operator) assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const violations = await element.evaluate(async el =>
    (await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}}))
      .violations.map(v=>({id:v.id,targets:v.nodes.map(n=>n.target)})));
  assert.deepEqual(violations,[]);
}
async function effortMeter(context) {
  const counts = {clicks:0,entries:0,navigations:0};
  await context.exposeBinding('recordTransferEffort',(_,kind)=>{if(kind in counts)counts[kind]++});
  await context.addInitScript(()=>{
    document.addEventListener('click',()=>void window.recordTransferEffort('clicks'),true);
    document.addEventListener('input',()=>void window.recordTransferEffort('entries'),true);
  });
  context.on('page',page=>page.on('framenavigated',frame=>{
    if(frame===page.mainFrame())counts.navigations++;
  }));
  return ()=>({...counts});
}
async function consent(who, requestId) {
  const measure = await effortMeter(who.context);
  const page = await who.context.newPage();
  await page.goto(who.origin,{waitUntil:'domcontentloaded',timeout:120000});
  await page.getByRole('button',{name:'مقترحات نقل الملكية',exact:true}).click({timeout:60000});
  await page.getByText('الالتزامات وقت المراجعة',{exact:true}).waitFor({timeout:30000});
  await accessibility(page,page.getByRole('heading',{name:'مراجعة نقل ملكية المتجر'}).locator('..').locator('..'));
  const before = measure();
  await page.getByRole('button',{name:'مراجعة الموافقة',exact:true}).click();
  const response = page.waitForResponse(r=>r.request().method()==='POST' &&
    new URL(r.url()).pathname.endsWith('/proposals/'+requestId+'/consent'));
  await page.getByRole('button',{name:'تأكيد موافقتي',exact:true}).click();
  assert.equal((await response).status(),200);
  await page.getByText('تم تسجيل الموافقة.',{exact:true}).waitFor({timeout:30000});
  const after = measure();
  return {page,effort:{clicks:after.clicks-before.clicks,entries:after.entries-before.entries,
    navigations:after.navigations-before.navigations}};
}

(async()=>{
  const browser = await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
  try {
    const operator = await login(browser,'operator');
    let owner = await login(browser,'merchant');
    let recipient = await login(browser,'customer','merchant');
    assert.equal(recipient.profile.merchantState,'active','Seed --store-ownership-demo first');
    let stores = await get(owner,'/me/store-workspaces');
    if(!stores.some(s=>s.name==='مخبز التجربة' && s.access==='owner')){
      [owner,recipient]=[recipient,owner];
      stores=await get(owner,'/me/store-workspaces');
    }
    const store = stores.find(s=>s.name==='مخبز التجربة' && s.access==='owner');
    assert.ok(store,'Synthetic bakery must be owned by the original merchant');
    const merchants = await get(operator,'/operator/merchants');
    const target = merchants.find(m=>m.personId===recipient.profile.personId && m.state==='active');
    assert.ok(target,'Synthetic recipient merchant missing');
    const base = '/operator/stores/'+store.storeId+'/ownership-transfer';
    const status = await get(operator,base);
    const snapshot = await get(operator,base+'/obligations');
    assert.equal(snapshot.revision,status.revision);
    const obligations = JSON.parse(snapshot.obligationsSnapshot);
    for(const field of ['orders','cashCustody','unpaidInvoices'])
      assert.ok(Array.isArray(obligations[field]),'Missing obligation category '+field);
    const measure = await effortMeter(operator.context);
    const op = await operator.context.newPage();
    await op.goto(operator.origin,{waitUntil:'domcontentloaded',timeout:120000});
    await op.getByRole('button',{name:'إدارة المتاجر',exact:false}).click({timeout:60000});
    await op.getByRole('button',{name:'اعتماد المتاجر',exact:false}).click();
    await op.getByRole('button',{name:'المتاجر المنشورة',exact:true}).click({timeout:30000});
    const row = op.getByRole('row').filter({has:op.getByRole('cell',{name:String(store.storeId),exact:true})});
    await row.getByRole('button',{name:'نقل الملكية',exact:true}).click({timeout:60000});
    const modal = op.getByRole('dialog');
    await modal.getByLabel('رقم التاجر الجديد').fill(String(target.id),{timeout:30000});
    for(const label of ['مرجع التحقق من المالك الحالي','مرجع التحقق من المالك الجديد','مرجع مراجعة الالتزامات'])
      await modal.getByLabel(label).fill(randomUUID());
    await modal.getByLabel('سبب النقل').fill('نقل ملكية تجريبي محلي');
    await modal.getByRole('button',{name:'مراجعة النقل'}).click();
    await modal.getByText('الالتزامات وقت المراجعة',{exact:true}).waitFor();
    await accessibility(op,'.ant-modal',true);
    const proposed = op.waitForResponse(r=>r.request().method()==='POST' &&
      new URL(r.url()).pathname.endsWith(base+'/proposals'));
    await modal.getByRole('button',{name:'إنشاء المقترح'}).click();
    const pr = await proposed;
    assert.equal(pr.status(),200,'Proposal must be recorded');
    const proposal = await pr.json();
    assert.equal(proposal.obligationsSnapshot,snapshot.obligationsSnapshot);
    assert.equal(proposal.fromConsentRef,null);assert.equal(proposal.toConsentRef,null);
    assert.equal(await modal.getByRole('button',{name:'تأكيد نقل الملكية'}).isDisabled(),true);
    const ownerConsent = await consent(owner,proposal.requestId);
    const recipientConsent = await consent(recipient,proposal.requestId);
    await modal.getByRole('button',{name:'تحديث الموافقات'}).click();
    const finalize = modal.getByRole('button',{name:'تأكيد نقل الملكية'});
    await finalize.waitFor();
    await op.waitForFunction(() => [...document.querySelectorAll('button')].some(button =>
      button.textContent.trim()==='تأكيد نقل الملكية' && !button.disabled),null,{timeout:30000});
    // Commit on the server, then discard the response to exercise the unknown-outcome path.
    let resolveCommit, rejectCommit;
    const committed = new Promise((resolve,reject)=>{resolveCommit=resolve;rejectCommit=reject});
    await op.route('**'+base,async route=>{
      if(route.request().method()!=='POST')return route.continue();
      let r;
      try {r = await route.fetch();} catch (error) {rejectCommit(error);return;}
      if(r.status()!==200){console.error('Transfer rejected',r.status(),await r.text(),
        'content-type',route.request().headers()['content-type'],
        'body keys',Object.keys(route.request().postDataJSON()||{}));
        rejectCommit(new Error('Transfer rejected'));await route.fulfill({response:r});return;}
      await route.abort('failed');
      resolveCommit(true);
    });
    await finalize.click();
    await modal.getByRole('button',{name:'استعادة الإيصال'}).waitFor({timeout:30000});
    let timeout;
    try {
      assert.equal(await Promise.race([committed,new Promise((_,reject)=>{
        timeout=setTimeout(()=>reject(new Error('Transfer response timed out')),30000);
      })]),true);
    } finally {clearTimeout(timeout);}
    await modal.getByRole('button',{name:'استعادة الإيصال'}).click();
    await modal.getByText(/تم نقل الملكية/).waitFor({timeout:30000});
    const after = await get(operator,base);
    assert.equal(after.ownerMerchantId,target.id);
    assert.equal(after.lastReceipt.requestId,proposal.requestId);
    const receipt = await get(operator,base+'/'+proposal.requestId);
    assert.deepEqual(receipt,after.lastReceipt);
    const oldWorkspaces = await get(owner,'/me/store-workspaces');
    const newWorkspaces = await get(recipient,'/me/store-workspaces');
    assert.ok(!oldWorkspaces.some(s=>s.storeId===store.storeId && s.access==='owner'));
    assert.ok(newWorkspaces.some(s=>s.storeId===store.storeId && s.access==='owner'));
    const denied = await owner.context.request.get(owner.origin+'/stores/'+store.storeId+'/preparation-estimate',
      {headers:owner.headers});
    assert.ok([401,403,404].includes(denied.status()),'Original owner access must be denied');
    await ownerConsent.page.reload({waitUntil:'domcontentloaded'});
    await ownerConsent.page.getByRole('button',{name:'مقترحات نقل الملكية',exact:true}).click({timeout:60000});
    await ownerConsent.page.getByText('لا يوجد مقترح متاح حاليًا.',{exact:true}).waitFor({timeout:30000});
    console.log('PASS ownership proposal, obligations, both consents, transfer, dropped-response recovery, access, RTL and axe',
      JSON.stringify({operatorTotal:measure(),ownerConsent:ownerConsent.effort,recipientConsent:recipientConsent.effort}));
  } finally {await browser.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
