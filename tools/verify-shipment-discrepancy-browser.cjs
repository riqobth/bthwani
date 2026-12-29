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
  const origin=`http://merchant.localhost:${port}`;
  const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(`${origin}/self-service/login/browser`,{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(`${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,{
   headers:{Accept:'application/json',Origin:origin,Referer:`${origin}/`},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();
  const openStock=async()=>{
   await page.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click({timeout:60000});
   await page.getByRole('button',{name:/عرض المخزون — خبز بر/}).first().click({timeout:60000});
   return page.getByTestId('stock-shipments');
  }
  await page.goto(origin);
  const card=await openStock();
  await card.getByRole('button',{name:'عرض الشحنات'}).click();
  const row=card.getByTestId(/^stock-shipment-/).filter({hasText:'ADVICE-DEMO'}).first();
  await row.waitFor({timeout:30000});
  const attempts={report:[],review:[]};
  await context.route('**/stock/shipments/*/discrepancies**',async route=>{
   const req=route.request();
   if(req.method()!=='POST')return route.continue();
   const kind=req.url().endsWith('/review')?'review':'report';
   attempts[kind].push(req.postDataJSON());
   if(attempts[kind].length===1){
    const response=await route.fetch();assert.ok(response.ok(),String(response.status()));
    return route.abort('failed');
   }
   return route.continue();
  });
  await row.getByRole('button',{name:'تسجيل فرق نقل'}).click();
  const form=row.getByTestId(/^shipment-discrepancy-form-/);
  await form.getByRole('button',{name:'زائد',exact:true}).click();
  const reason=`Synthetic recovery ${Date.now()}`;
  await form.getByLabel('كمية الفرق').fill('1');
  await form.getByLabel('سبب الفرق').fill(reason);
  await form.getByRole('button',{name:'مراجعة بلاغ الفرق'}).click();
  await form.getByRole('button',{name:'تأكيد تسجيل الفرق'}).click();
  await card.getByRole('button',{name:'إعادة التحقق من فرق الشحنة'}).waitFor();
  await page.reload();
  const restored=await openStock();
  await restored.getByRole('button',{name:'إعادة التحقق من فرق الشحنة'}).click();
  await restored.getByText(reason,{exact:false}).waitFor({timeout:30000});
  assert.equal(attempts.report.length,2);assert.deepEqual(attempts.report[0],attempts.report[1]);
  const restoredRow=restored.getByTestId(/^stock-shipment-/).filter({hasText:'ADVICE-DEMO'}).first();
  await restoredRow.getByRole('button',{name:'فروقات الشحنة'}).click();
  const entryBlock=restoredRow.getByText(reason,{exact:false}).locator('..');
  await entryBlock.getByRole('button',{name:'رفض الفرق'}).click();
  await entryBlock.getByLabel('ملاحظة مراجعة الفرق').fill('Verified synthetic count');
  await entryBlock.getByRole('button',{name:'تأكيد القرار'}).click();
  await restored.getByRole('button',{name:'إعادة التحقق من فرق الشحنة'}).waitFor();
  await restored.getByRole('button',{name:'إعادة التحقق من فرق الشحنة'}).click();
  await restoredRow.getByText(/مرفوض/).first().waitFor({timeout:30000});
  assert.equal(attempts.review.length,2);assert.deepEqual(attempts.review[0],attempts.review[1]);
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=>(await window.axe.run(document.querySelector('[data-testid="stock-shipments"]'),
   {runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  console.log('PASS discrepancy report and review lost-response recovery, reload, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
