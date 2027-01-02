// Browser checks against the local synthetic profile only.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and numeric port');
async function login(browser,role,identity=role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin=`http://${role}.localhost:${port}`;
 const [identifier,password]=fs.readFileSync(path.join(state,`${identity}.txt`),'utf8').trim().split('\n');
 const flow=await(await context.request.get(`${origin}/self-service/login/browser`,{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const res=await context.request.post(`${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,{
  headers:{Accept:'application/json',Origin:origin,Referer:`${origin}/`},
  data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(res.ok()||res.status()===303);
 return {context,origin,page:await context.newPage()};
}
async function audit(page,element){
 await element.waitFor({state:'visible',timeout:60000});
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await page.addScriptTag({path:axe});
 const errors=await element.evaluate(async el=>(await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
 assert.deepEqual(errors,[]);
}
module.exports={chromium,login,audit};
