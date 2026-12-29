// Run with the local --stock-advice-demo scenario.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const origin='http://merchant.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();await page.goto(origin);
  await page.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click({timeout:60000});
  await page.getByRole('button',{name:/عرض المخزون — خبز بر/}).first().click({timeout:60000});
  const card=page.getByTestId('stock-advice');
  let reads=0,writes=0;
  await context.route('**/replenishment-evidence',async route=>{
   reads++;if(route.request().method()!=='GET')writes++;
   if(reads===1)return route.abort('failed');
   return route.continue();
  });
  await card.getByRole('button',{name:'عرض تقدير المخزون'}).click();
  await card.getByRole('alert').waitFor({timeout:30000});
  await card.getByRole('button',{name:'عرض تقدير المخزون'}).click();
  await card.getByText(/النقل الداخلي المؤكد الجاري للمواقع النشطة · 2/).waitFor({timeout:30000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=>(await window.axe.run(document.querySelector('[data-testid="stock-advice"]'),
   {runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  if(await card.getByRole('textbox',{name:'مدة التوريد بالأيام'}).count()){
   await card.getByRole('textbox',{name:'مدة التوريد بالأيام'}).fill('2');
   await card.getByText(/الكمية المقترحة/).waitFor();
  }else await card.getByText('لا يتوفر يوم كامل من السجل بعد.').waitFor();
  await card.getByRole('button',{name:'تحديث التقدير'}).click();
  await card.getByText(/النقل الداخلي المؤكد الجاري للمواقع النشطة · 2/).waitFor();
  assert.equal(writes,0);assert.equal(reads,3);
  console.log('PASS stock advice, confirmed transfer, retry, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
