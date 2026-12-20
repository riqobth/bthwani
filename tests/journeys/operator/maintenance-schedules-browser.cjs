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
   await page.getByRole('button',{name:'عرض الجدولة',exact:true}).click();
  };
  await open();
  await page.getByLabel('مركبة الجدولة',{exact:true}).click();
  await page.getByText(/TEST-1 · Toyota/).click();
  await page.getByLabel('تاريخ الاستحقاق',{exact:true}).fill(day);
  const endpoint=url=>url.pathname==='/operator/fleet/maintenance-schedules';
  let input,result;
  await page.route(endpoint,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   input=route.request().postDataJSON();const response=await route.fetch();
   assert.equal(response.status(),200);result=await response.json();await route.abort();
  });
  await page.getByRole('button',{name:'مراجعة الجدولة',exact:true}).click();
  await page.getByRole('button',{name:'تأكيد الجدولة',exact:true}).click();
  await page.getByText('تعذر تأكيد النتيجة. أعد التحقق من الطلب نفسه.').waitFor();
  await page.unroute(endpoint);await page.reload();await open();
  const retry=page.getByRole('button',{name:'إعادة التحقق من الجدولة المعلقة',exact:true});
  await retry.waitFor();const pending=page.waitForResponse(r=>endpoint(new URL(r.url()))&&r.request().method()==='POST');
  await retry.click();const response=await pending;
  assert.deepEqual(response.request().postDataJSON(),input);assert.deepEqual(await response.json(),result);
  const link=page.getByRole('button',{name:'ربط صيانة منجزة',exact:true}).first();
  await link.click();
  await page.getByLabel('سجل الصيانة المنجزة').click();
  await page.getByText(/تغيير الزيت/).click();
  await page.getByRole('button',{name:'مراجعة الإنجاز',exact:true}).click();
  const completed=page.waitForResponse(r=>endpoint(new URL(r.url()))&&r.request().method()==='POST');
  await page.getByRole('button',{name:'تأكيد الجدولة',exact:true}).click();
  const done=await completed;assert.equal(done.status(),200);
  const schedule=await done.json();assert.equal(schedule.revision,2);assert.ok(schedule.lastMaintenanceId);
  console.log('PASS maintenance schedule recovery and linked completion');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error('Maintenance schedules browser:',e.message);process.exitCode=1});
