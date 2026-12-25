const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
async function verify(){
 const [origin,email,password,storeName,itemId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  await serveFixtureRole(page,origin,'merchant');
  await coverage.start(page,'merchant',origin);await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const inspect=async()=>{
   await openMerchantSection(page,'المنتجات والمخزون',storeName);
   const row=page.getByTestId('catalog-offer-'+itemId);
   await row.getByRole('button',{name:'عرض المخزون — صنف جرد',exact:true}).click();
   return row.getByTestId('lot-count-panel');
  };
  let panel=await inspect();
  await panel.getByRole('button',{name:'جرد الدفعات حسب الموقع',exact:true}).click();
  await panel.getByRole('button',{name:/A · .* · متاح 0 · محجوز 2/}).click();
  await panel.getByLabel('العدد الفعلي للدفعة').fill('١');
  assert.equal(await panel.getByRole('button',{name:'مراجعة جرد الدفعة',exact:true}).isDisabled(),true);
  await panel.getByLabel('العدد الفعلي للدفعة').fill('٣');
  await panel.getByLabel('سبب جرد الدفعة أو الفرق').fill('فرق العد الفعلي');
  await panel.getByRole('button',{name:'مراجعة جرد الدفعة',exact:true}).click();
  let input,result;
  const path=u=>u.pathname.endsWith('/count-lots');
  await page.route(path,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   input=route.request().postDataJSON();const response=await route.fetch();
   assert.equal(response.status(),200);result=await response.json();
   assert.equal(result.reason,'فرق العد الفعلي');assert.equal(result.differenceQty,'1');assert.ok(result.approvedBy);
   await route.abort();
  });
  await panel.getByRole('button',{name:'تأكيد جرد الدفعة',exact:true}).click();
  await panel.getByText('النتيجة غير مؤكدة. أعد التحقق من الجرد نفسه.',{exact:true}).waitFor();
  await page.unroute(path);await coverage.checkpoint(page);await page.reload();panel=await inspect();
  await panel.getByRole('button',{name:'جرد الدفعات حسب الموقع',exact:true}).click();
  const response=page.waitForResponse(r=>path(new URL(r.url()))&&r.request().method()==='POST');
  await panel.getByRole('button',{name:'إعادة التحقق من جرد الدفعة',exact:true}).click();
  const replay=await response;assert.deepEqual(replay.request().postDataJSON(),input);assert.deepEqual(await replay.json(),result);
  await panel.getByText('سُجّل جرد الدفعة. حدّث الأرصدة قبل جرد جديد.',{exact:true}).waitFor();
  await panel.getByText(/السبب فرق العد الفعلي · اعتمد مالك المتجر/).waitFor();
  const history=page.getByTestId('count-approvals-'+result.stockId);
  await history.getByRole('button',{name:'عرض سجل اعتمادات الجرد',exact:true}).click();
  await history.getByText(/السبب: فرق العد الفعلي/).first().waitFor();
  await history.getByText(/اعتمد مالك المتجر/).first().waitFor();
  await history.getByText(/الدفعة: A/).waitFor();
  console.log('PASS Merchant counts held lots and recovers a lost response');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
}
verify().catch(e=>{console.error('Lot count browser:',e.message);process.exitCode=1});
