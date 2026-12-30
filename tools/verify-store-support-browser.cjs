const assert=require('node:assert/strict');
const fs=require('node:fs');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||require('node:path').join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE;
const axe=process.env.BTHWANI_AXE_PATH;
if(!state||!axe)throw Error('Provide BTHWANI_SYNTHETIC_STATE and BTHWANI_AXE_PATH');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin=`http://${role}.localhost:${process.env.BTHWANI_PORT||'60279'}`;
 const [identifier,password]=fs.readFileSync(require('node:path').join(state,`${role}.txt`),'utf8').trim().split('\n');
 const flow=await(await context.request.get(`${origin}/self-service/login/browser`,{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=await context.request.post(`${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,{headers:{Accept:'application/json',Origin:origin,Referer:`${origin}/`},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(response.ok()||response.status()===303);
 return {context,origin,page:await context.newPage()};
}
async function audit(page){
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await page.addScriptTag({path:axe});
 const violations=await page.evaluate(async()=> (await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>({id:v.id,nodes:v.nodes.map(n=>n.html)})));
 assert.deepEqual(violations,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const m=await login(browser,'merchant'),o=await login(browser,'operator');
  await o.page.goto(`${o.origin}/#/support`);
  const row=o.page.locator('.operator-case-row').filter({hasText:'طلب ضمان تجريبي'});
  await row.waitFor({timeout:60000});
  const caseId=Number((await row.innerText()).match(/حالة #([0-9]+)/)[1]);
  await row.getByRole('button',{name:'عرض التفاصيل'}).click();
  await o.page.getByRole('button',{name:'طلب الوصول من مالك المتجر'}).click();
  await o.page.getByText('أُرسل طلب الوصول إلى مالك المتجر.').waitFor();
  await m.page.goto(`${m.origin}/?section=orders`);
  await m.page.getByRole('button',{name:'وصول الدعم المؤقت'}).click({timeout:60000});
  const caseButton=m.page.getByRole('button',{name:new RegExp(`حالة #${caseId} · طلب`)}).first();
  await caseButton.waitFor({timeout:30000});
  await caseButton.click();
  assert.equal(await m.page.getByLabel('معرّف موظف الدعم').inputValue(),'5');
  await m.page.getByRole('textbox',{name:'سبب الإجراء'}).fill('مراجعة تجريبية');
  await m.page.getByRole('button',{name:'مراجعة الإجراء'}).click();
  await audit(m.page);
  await m.page.getByRole('button',{name:'تأكيد الإجراء'}).click();
  await m.page.getByText('تم تسجيل الإجراء.').waitFor();
  await o.page.getByRole('button',{name:'قراءة البيانات المصرّح بها'}).click();
  await o.page.getByText(/طلب #[0-9]+ · متجر #[0-9]+/).waitFor();
  await audit(o.page);
  await m.page.getByRole('button',{name:'سجل قراءة بيانات المتجر'}).first().click();
  await m.page.getByText('موظف الدعم #5',{exact:false}).first().waitFor();
  await m.page.getByRole('button',{name:'سحب الوصول'}).first().click();
  await m.page.getByRole('textbox',{name:'سبب الإجراء'}).fill('انتهت المراجعة');
  await m.page.getByRole('button',{name:'مراجعة الإجراء'}).click();
  await m.page.getByRole('button',{name:'تأكيد الإجراء'}).click();
  await m.page.getByText('تم تسجيل الإجراء.').waitFor();
  await o.page.getByRole('button',{name:'إعادة التحقق والقراءة'}).click();
  await o.page.getByText('لا يوجد وصول ساري لهذه الحالة. اطلب تفويضًا من مالك المتجر.').waitFor();
  console.log('PASS real Merchant grant and revoke, Operator read denial, RTL and axe',caseId);
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
