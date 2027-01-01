// Uses an existing local synthetic order. Intercepts the browser print dialog.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:390,height:844}});
  const origin='http://customer.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'customer.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const response=await context.request.get(origin+'/orders');assert.equal(response.status(),200);
  const orders=await response.json();assert.ok(Array.isArray(orders)&&orders.length,'No synthetic order available');
  await context.addInitScript(()=>{window.print=()=>{window.__printInvoked=true}});
  const page=await context.newPage();await page.goto(origin+'/?order='+orders[0].id);
  const button=page.getByRole('button',{name:'طباعة ملخص الطلب',exact:true});
  await button.waitFor({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  assert.deepEqual(await page.evaluate(async()=>(await window.axe.run(document,{
   runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}
  })).violations.map(v=>v.id)),[]);
  await button.click();
  const frame=page.locator('iframe[title="طباعة ملخص الطلب"]');
  await frame.waitFor();
  const info=await frame.evaluate(el=>({invoked:el.contentWindow.__printInvoked,dir:el.contentDocument.documentElement.dir,
   content:el.contentDocument.body.textContent}));
  assert.equal(info.invoked,true);assert.equal(info.dir,'rtl');assert.match(info.content,/ملخص الطلب/);
  console.log('PASS receipt print opens isolated RTL document with the recorded order');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
