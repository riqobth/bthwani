// Run against the local --delivery-tracking-demo scenario. No bearer tokens are logged.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,id=Number(process.env.ORDER_ID);
const axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!Number.isSafeInteger(id)||id<1||!axe||!/^\d+$/.test(port))throw new Error('Synthetic state, order ID and axe path required');
const origin='http://customer.localhost:'+port;
async function login(context){
 const [identifier,password]=fs.readFileSync(path.join(state,'customer.txt'),'utf8').trim().split('\n');
 const flow=await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}});
 assert.equal(flow.status(),200);
 const data=await flow.json(),csrf_token=data.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(data.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(response.ok()||response.status()===303);
}
async function audit(page,selector){
 await page.addScriptTag({path:axe});
 const violations=await page.evaluate(async selector=>(await window.axe.run(document.querySelector(selector),{
  runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id),selector);
 assert.deepEqual(violations,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const owner=await browser.newContext({locale:'ar',viewport:{width:1400,height:1000}});
  await login(owner);
  const page=await owner.newPage();
  await page.goto(origin+'/?order='+id);
  const panel=page.getByTestId('delivery-tracking-share');
  await panel.getByRole('button',{name:'إنشاء رابط مشاركة'}).waitFor({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await audit(page,'[data-testid="delivery-tracking-share"]');
  let writes=0,firstBody;
  await owner.route('**/me/order-delivery-tracking/**',async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   writes++;
   if(writes===1){
    firstBody=route.request().postDataJSON();
    const response=await route.fetch();
    assert.equal(response.status(),200);
    return route.abort('failed');
   }
   if(writes===2)assert.deepEqual(route.request().postDataJSON(),firstBody);
   return route.continue();
  });
  await panel.getByRole('button',{name:'إنشاء رابط مشاركة'}).evaluate(el=>{el.click();el.click()});
  await panel.getByRole('button',{name:'إعادة محاولة الإجراء نفسه'}).waitFor();
  assert.equal(writes,1);
  await panel.getByRole('button',{name:'إعادة محاولة الإجراء نفسه'}).click();
  await panel.getByRole('button',{name:'مشاركة الرابط'}).waitFor();
  assert.equal(writes,2);
  const link=origin+'/?tracking=1#'+firstBody.token;
  const recipient=await browser.newContext({locale:'ar'});
  const publicPage=await recipient.newPage();
  const urls=[];
  publicPage.on('request',r=>urls.push(r.url()));
  await publicPage.goto(link);
  await publicPage.getByText('أُسند التوصيل').waitFor({timeout:60000});
  assert.ok(urls.every(url=>!url.includes(firstBody.token)));
  await audit(publicPage,'[role="main"]');
  await panel.getByRole('button',{name:'إلغاء الرابط'}).click();
  await panel.getByText('أُلغي رابط المشاركة.').waitFor();
  await publicPage.getByRole('button',{name:'تحديث الحالة'}).click();
  await publicPage.getByText('الرابط غير صالح أو انتهت صلاحيته أو أُلغي.',{exact:false}).waitFor();
  assert.equal(await publicPage.getByText('أُسند التوصيل').count(),0);
  console.log('PASS owner creation, rapid tap, lost response replay, anonymous projection, revocation, RTL and scoped axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
