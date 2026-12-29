// Verify Merchant External Delivery panel: quote submission, fee & non-goods-value notice,
// Arabic RTL direction, and zero axe WCAG 2.1 AA violations.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE, port=process.env.BTHWANI_PORT||'60279';
if(!state||!process.env.BTHWANI_AXE_PATH||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path, and local port');

async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin=`http://${role}.localhost:${port}`;
 const [identifier,password]=fs.readFileSync(`${state}/${role}.txt`,'utf8').trim().split('\n');
 const flow=await (await context.request.get(`${origin}/self-service/login/browser`,{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const res=await context.request.post(`${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,{
  headers:{Accept:'application/json',Origin:origin,Referer:`${origin}/`},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(res.ok()||res.status()===303);
 return {context,origin,page:await context.newPage()};
}

async function audit(page){
 await page.addScriptTag({path:process.env.BTHWANI_AXE_PATH});
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 const violations=await page.evaluate(async()=>(await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
 assert.deepEqual(violations,[]);
}

(async()=>{
 const b=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const merchant=await login(b,'merchant');
  await merchant.page.goto(`${merchant.origin}/?section=orders`);
  const panel=merchant.page.getByTestId('merchant-external-delivery');
  await panel.waitFor({timeout:60000});
  await panel.getByText(/لا تُسجّل قيمة البضاعة الخارجية ضمن مبيعات بثواني/).waitFor({timeout:15000});

  const cityField=panel.getByLabel('مدينة الاستلام');
  if(!(await cityField.inputValue()).trim())await cityField.fill('صنعاء');
  const pickupField=panel.getByLabel('عنوان الاستلام');
  if(!(await pickupField.inputValue()).trim())await pickupField.fill('شارع الزبيري - جولة عصر');
  await panel.getByLabel('اسم المستلم').fill('سالم التجربة');
  await panel.getByLabel('هاتف المستلم').fill('770001234');
  await panel.getByLabel('عنوان التسليم').fill('حي حدة - شارع إيران');
  await panel.getByLabel('المسافة بالمتر').fill('2500');
  await panel.getByRole('button',{name:'طلب تسعيرة التوصيل'}).click();

  const result=merchant.page.getByTestId('merchant-external-delivery-result');
  await result.waitFor({timeout:60000});
  await result.getByText(/رسوم التوصيل:/).waitFor({timeout:15000});
  await result.getByText(/لا يُحتسب كمبيعات في بثواني/).waitFor({timeout:15000});
  await audit(merchant.page);
  console.log('PASS external delivery quote, non-goods-value invariant, RTL and axe');
 }finally{await b.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
