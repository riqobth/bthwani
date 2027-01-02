// Run against the local synthetic Merchant workspace. All commission writes are intercepted.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,port=process.env.BTHWANI_PORT||'60279';
if(!state||!/^\d+$/.test(port))throw Error('Provide synthetic state and local port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:390,height:844}});
  const origin='http://merchant.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();
  let writes=[],settled=false;
  await page.route('**/merchant/pickup-commission',async route=>{
   if(route.request().method()==='GET')return route.fulfill({json:[{currency:'YER',outstandingMinor:settled?0:15,availableMinor:settled?5:20}]});
   const input=route.request().postDataJSON();writes.push(input);
   if(writes.length===1)return route.abort('failed');
   settled=true;return route.fulfill({json:{...input,entryId:123}});
  });
  await page.goto(origin+'/?section=finance');
  await page.getByText('عمولة الاستلام النقدي',{exact:true}).waitFor({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.getByRole('button',{name:/تسديد/}).click();
  await page.getByText('لم تتأكد نتيجة التسوية. أعد المحاولة بالمرجع نفسه.').waitFor();
  await page.reload();
  await page.getByRole('button',{name:'التحقق وإعادة المحاولة'}).click({timeout:60000});
  await page.getByText('تمت تسوية العمولة.').waitFor();
  assert.equal(writes.length,2);assert.deepEqual(writes[0],writes[1]);
  assert.equal(await page.getByRole('button',{name:/تسديد/}).count(),0);
  if(process.env.BTHWANI_AXE_PATH){
   await page.addScriptTag({path:process.env.BTHWANI_AXE_PATH});
   const violations=await page.getByTestId('merchant-pickup-commission').evaluate(async el=>(await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
   assert.deepEqual(violations,[]);
  }
  console.log('PASS Merchant commission RTL, lost response, reload, same-request recovery and balance readback');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
