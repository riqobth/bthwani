const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
async function run(){
 const [origin,[email,password],orderId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:1200,height:850}});
  await serveFixtureRole(page,origin,'operator');
  await coverage.start(page,'operator',origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await openOperatorSection(page,'دفتر الأستاذ');
  const filter=page.getByRole('button',{name:'عرض الطلبات التي تحتاج مطابقة',exact:true});
  await filter.click();
  const queue=page.getByRole('region',{name:'طلبات مكتملة بانتظار التسوية'});
  const row=queue.getByRole('row').filter({has:page.getByRole('cell',{name:String(orderId),exact:true})});
  await row.waitFor();
  assert.equal(await row.getByRole('button',{name:'تسوية الطلب',exact:true}).isDisabled(),true);
  await page.getByText(/آخر قراءة للقائمة/).waitFor();
  await page.route('**/operator/orders/unsettled',async route=>{
   const response=await route.fetch(),rows=await response.json();
   await route.fulfill({response,json:rows.filter(r=>r.orderId!==orderId)});
  });
  await page.getByRole('button',{name:'تحديث الدفتر',exact:true}).click();
  await page.getByText('لا توجد طلبات تحتاج مطابقة شروط العمولة',{exact:true}).waitFor();
  await page.getByRole('button',{name:'عرض جميع طلبات التسوية',exact:true}).click();
  await page.unroute('**/operator/orders/unsettled');
  const refreshed=page.waitForResponse(response=>new URL(response.url()).pathname==='/operator/orders/unsettled'&&response.status()===200);
  await page.getByRole('button',{name:'تحديث الدفتر',exact:true}).click();
  assert.equal((await refreshed).status(),200);
  await row.waitFor();
  await page.getByRole('button',{name:'عرض الطلبات التي تحتاج مطابقة',exact:true}).waitFor();
  console.log('PASS settlement attention, blocked action and refresh recovery');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
}
run().catch(e=>{console.error(e);process.exitCode=1});
