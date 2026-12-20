const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [origin,[email,password],day]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:1280,height:800}});
  await serveFixtureRole(page,origin,'operator');
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const open=async()=>{
   await openOperatorSection(page,'الأسطول والمركبات');
   await page.getByRole('button',{name:'عرض الصيانة',exact:true}).click();
   await page.getByText('تغيير الزيت',{exact:true}).waitFor();
  }
  await open();
  const review=page.getByRole('button',{name:'مراجعة الصيانة',exact:true});
  await page.getByLabel('المركبة',{exact:true}).click();
  await page.getByText(/TEST-1 · Toyota/).click();
  await page.getByLabel('تاريخ الإنجاز',{exact:true}).fill(day);
  await page.getByLabel('وصف العمل',{exact:true}).fill('فحص المرشح');
  let input,result;
  const endpoint=url=>url.pathname==='/operator/fleet/vehicle-maintenance';
  await page.route(endpoint,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   input=route.request().postDataJSON();
   const response=await route.fetch();assert.equal(response.status(),200);
   result=await response.json();await route.abort();
  });
  await review.click();
  await page.getByRole('button',{name:'تأكيد تسجيل الصيانة',exact:true}).click();
  await page.getByText(/لم تتأكد النتيجة/).waitFor();
  await page.unroute(endpoint);
  await page.reload();
  await open();
  await page.getByText(/توجد محاولة غير مؤكدة/).waitFor();
  await page.getByLabel('وصف العمل',{exact:true}).fill('فحص المرشح');
  await review.click();
  const response=page.waitForResponse(r=>endpoint(new URL(r.url()))&&r.request().method()==='POST');
  await page.getByRole('button',{name:'تأكيد تسجيل الصيانة',exact:true}).click();
  const replay=await response;
  assert.deepEqual(replay.request().postDataJSON(),input);
  assert.deepEqual(await replay.json(),result);
  await page.getByText('فحص المرشح',{exact:true}).waitFor();
  assert.equal(await page.getByText('فحص المرشح',{exact:true}).count(),1);
  console.log('PASS Operator maintenance records once and recovers a lost response after reload');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error('Vehicle maintenance browser:',e.message);process.exitCode=1});
