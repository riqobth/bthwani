// Local synthetic profile only. A draw is durable and is replayed on later runs.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe)throw Error('Provide synthetic state and axe path');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin=`http://${role}.localhost:${port}`;
 const [identifier,password]=fs.readFileSync(path.join(state,`${role}.txt`),'utf8').trim().split('\n');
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
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const customer=await login(browser,'customer'),operator=await login(browser,'operator');
  await customer.page.goto(`${customer.origin}/?subscriptions=1`,{waitUntil:'domcontentloaded',timeout:120000});
  const wheel=customer.page.getByTestId('synthetic-prize-wheel');
  await audit(customer.page,wheel);
  const spin=wheel.getByRole('button',{name:'تدوير عجلة الجوائز التجريبية'});
  const canSpin=await spin.isVisible();
  await customer.page.evaluate(()=>{window.wheelClicks=0;document.addEventListener('click',()=>window.wheelClicks++,true)});
  if(canSpin)await spin.click();
  const result=wheel.getByText(/نتيجتك المحفوظة/);
  await result.waitFor({timeout:30000});const saved=await result.textContent();
  assert.equal(await customer.page.evaluate(()=>window.wheelClicks),canSpin?1:0);
  await customer.page.reload({waitUntil:'domcontentloaded'});
  await result.waitFor({timeout:60000});assert.equal(await result.textContent(),saved);
  await operator.page.goto(`${operator.origin}/#/feature-feasibility`,{waitUntil:'domcontentloaded',timeout:120000});
  const panel=operator.page.locator('section[aria-label="دراسات الجدوى"]');
  await panel.getByText('النقاط المتبقية',{exact:true}).waitFor({timeout:60000});
  await audit(operator.page,panel);
  const cap=panel.getByRole('spinbutton',{name:'الميزانية الجديدة بالنقاط'});
  const initial=Number(await cap.inputValue());
  assert.ok(initial>0&&initial<1000000);
  const requests=[];
  await operator.page.route('**/operator/development/prize-wheel/budget',async route=>{
   requests.push(route.request().postDataJSON());
   if(requests.length===1){const response=await route.fetch();assert.ok(response.ok());await route.abort('failed')}
   else await route.continue();
  });
  await cap.fill(String(initial+1));
  await panel.getByRole('button',{name:'مراجعة الميزانية'}).click();
  await panel.getByRole('button',{name:'تأكيد التعديل'}).click();
  await panel.getByText('لم تتأكد النتيجة. أعد إرسال الطلب نفسه بعد استعادة الاتصال.').waitFor();
  await panel.getByRole('button',{name:'إعادة إرسال الطلب المحفوظ'}).click();
  await panel.getByText('تم حفظ الميزانية التجريبية.').waitFor();
  assert.equal(requests.length,2);assert.deepEqual(requests[0],requests[1]);
  await cap.fill(String(initial));
  await panel.getByRole('button',{name:'مراجعة الميزانية'}).click();
  await panel.getByRole('button',{name:'تأكيد التعديل'}).click();
  await panel.getByText('تم حفظ الميزانية التجريبية.').waitFor();
  assert.equal(requests.length,3);
  console.log(`PASS synthetic wheel draw, budget conflict recovery, operator aggregate, Arabic RTL and axe; draw clicks: ${canSpin?1:0}`);
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
