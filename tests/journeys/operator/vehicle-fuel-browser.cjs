const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [origin,[email,password],day]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:1280,height:800}});
  await serveFixtureRole(page,origin,'operator');
  await coverage.start(page,'operator',origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const open=async()=>{
   await openOperatorSection(page,'الأسطول والمركبات');
   await page.getByRole('button',{name:'عرض الوقود',exact:true}).click();
   await page.getByText('Receipt 1',{exact:true}).waitFor();
  };
  await open();
  await page.getByLabel('المركبة',{exact:true}).click();
  await page.getByText(/FUEL-1 · Toyota/).click();
  await page.getByLabel('نوع الوقود',{exact:true}).click();
  await page.getByText('ديزل',{exact:true}).click();
  await page.getByLabel('الكمية باللتر',{exact:true}).fill('١٢٫٥٥');
  await page.getByLabel('قراءة العداد بالكيلومتر',{exact:true}).fill('١٢٣');
  await page.getByLabel('تاريخ التعبئة',{exact:true}).fill(day);
  await page.getByLabel('مرجع التعبئة',{exact:true}).fill('Receipt 2');
  let input,result;
  const endpoint=url=>url.pathname==='/operator/fleet/vehicle-fuel-reports';
  await page.route(endpoint,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   input=route.request().postDataJSON();
   const response=await route.fetch();assert.equal(response.status(),200);
   result=await response.json();await route.abort();
  });
  await page.getByRole('button',{name:'مراجعة تقرير الوقود',exact:true}).click();
  await page.getByRole('button',{name:'تأكيد تقرير الوقود',exact:true}).click();
  await page.getByText(/لم تتأكد النتيجة/).waitFor();
  assert.equal(input.volumeMl,12550);assert.equal(input.odometerKm,123);
  await page.unroute(endpoint);
  await coverage.checkpoint(page);await page.reload();await open();
  await page.getByText(/توجد محاولة غير مؤكدة/).waitFor();
  await page.getByLabel('مرجع التعبئة',{exact:true}).fill('Receipt 2');
  await page.getByRole('button',{name:'مراجعة تقرير الوقود',exact:true}).click();
  const response=page.waitForResponse(r=>endpoint(new URL(r.url()))&&r.request().method()==='POST');
  await page.getByRole('button',{name:'تأكيد تقرير الوقود',exact:true}).click();
  const replay=await response;
  assert.deepEqual(replay.request().postDataJSON(),input);
  assert.deepEqual(await replay.json(),result);
  await page.getByText('Receipt 2',{exact:true}).waitFor();
  assert.equal(await page.getByText('Receipt 2',{exact:true}).count(),1);
  console.log('PASS Operator fuel reports preserve exact volume and recover a lost response');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error('Vehicle fuel browser:',e.message);process.exitCode=1});
