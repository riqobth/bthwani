// Verify managed promotional popups in the local synthetic market.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe)throw Error('Provide synthetic state and axe path');
async function login(browser,identity,host){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+host+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(path.join(state,identity+'.txt'),'utf8').trim().split('\n');
 const flow=await(await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const result=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(result.ok()||result.status()===303);
 return {context,origin,page:await context.newPage()};
}
async function audit(page){
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await page.addScriptTag({path:axe});
 const violations=await page.evaluate(async()=>(await window.axe.run(document,{
  runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>({id:v.id,targets:v.nodes.map(n=>n.target)})));
 assert.deepEqual(violations,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 let cleanup;
 try{
  const merchant=await login(browser,'merchant','merchant'),operator=await login(browser,'operator','operator');
  const stores=await merchant.context.request.get(merchant.origin+'/stores');
  const scope=stores.headers()['x-merchant-context'];assert.ok(scope);
  const store=(await stores.json()).find(s=>s.name==='مخبز التجربة');assert.ok(store);
  const code='POP'+Date.now().toString(36).toUpperCase(),title='عرض هادئ '+code;
  const headers={'X-Merchant-Context':scope,Origin:merchant.origin};
  const coupon=await merchant.context.request.post(merchant.origin+'/stores/'+store.id+'/coupons',{
   headers,data:{code,title,discountType:'percent_bps',discountValue:500,minSubtotalMinor:0,active:true}});
  assert.equal(coupon.status(),201);const couponId=(await coupon.json()).id;
  const created=await merchant.context.request.post(merchant.origin+'/stores/'+store.id+'/marketing/campaigns',{
   headers,data:{couponId,title,startsAt:new Date(Date.now()-60000).toISOString(),
    endsAt:new Date(Date.now()+86400000).toISOString(),platformOptIn:true}});
  assert.ok(created.ok());const campaign=await created.json();
  const featured=await operator.context.request.post(operator.origin+'/operator/marketing/campaigns/'+campaign.id+'/feature',{
   headers:{Origin:operator.origin},data:{revision:campaign.revision,featured:true}});
  assert.ok(featured.ok(),'Feature campaign '+featured.status());
  const active=await featured.json();
  cleanup=async()=>{
   const off=await operator.context.request.post(operator.origin+'/operator/marketing/campaigns/'+campaign.id+'/feature',{
    headers:{Origin:operator.origin},data:{revision:active.revision,featured:false}});
   assert.ok(off.ok(),'Unfeature synthetic campaign '+off.status());
   const state=await off.json();
   const stopped=await merchant.context.request.post(merchant.origin+'/stores/'+store.id+'/marketing/campaigns/'+campaign.id+'/state',{
    headers,data:{revision:state.revision,enabled:false,platformOptIn:false}});
   assert.ok(stopped.ok(),'Stop synthetic campaign '+stopped.status());
  };
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const page=await context.newPage(),origin='http://customer.localhost:'+(process.env.BTHWANI_PORT||'60279');
  await page.goto(origin+'/');
  const popup=page.getByTestId('gentle-promo-popup');
  await popup.getByText(title,{exact:true}).waitFor({timeout:60000});
  await audit(page);
  await popup.getByRole('button',{name:'إغلاق العرض'}).click();
  await popup.waitFor({state:'hidden'});
  await page.reload();
  await page.getByTestId('customer-promo-campaigns-strip').waitFor({timeout:60000});
  assert.equal(await popup.count(),0);
  assert.ok(await page.evaluate(()=>localStorage.getItem('bthwani.gentle_promo.last_shown')));
  await context.close();
  const linked=await browser.newContext({locale:'ar'}),linkedPage=await linked.newPage();
  await linkedPage.goto(origin+'/');
  await linkedPage.getByTestId('gentle-promo-popup').getByRole('button',{name:'عرض التفاصيل'}).click({timeout:60000});
  await linkedPage.waitForURL(url=>url.pathname.includes('/store/'+store.id)&&url.searchParams.get('campaign')===String(campaign.id));
  await linked.close();
  console.log('PASS managed popup, dismissal, persisted cooldown, campaign navigation, RTL and axe');
 }finally{try{if(cleanup)await cleanup()}finally{await browser.close()}}
})().catch(e=>{console.error(e.message);process.exitCode=1});
