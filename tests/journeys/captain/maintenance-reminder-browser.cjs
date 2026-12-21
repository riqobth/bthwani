const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [origin,[email,password]]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await serveFixtureRole(page,origin,'captain');
  await coverage.start(page,'captain',origin);
  await page.goto(origin+'/?page=vehicle');
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const open=async()=>{await page.getByRole('button',{name:'تذكير صيانة شخصي',exact:true}).click()};
  await open();
  const endpoint=url=>url.pathname==='/captain/maintenance-reminder';
  let input,result;
  await page.route(endpoint,async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   input=route.request().postDataJSON();const response=await route.fetch();
   assert.equal(response.status(),200);result=await response.json();await route.abort();
  });
  await page.getByRole('button',{name:'30 يومًا',exact:true}).click();
  await page.getByText('التذكير محفوظ.',{exact:true}).waitFor();
  assert.ok(result.nextDue);assert.equal(input.nextDue,result.nextDue);
  await page.unroute(endpoint);await coverage.checkpoint(page);await page.reload();await open();
  await page.getByText(result.nextDue,{exact:false}).waitFor();
  const cleared=page.waitForResponse(r=>endpoint(new URL(r.url()))&&r.request().method()==='PUT');
  await page.getByRole('button',{name:'تمت الصيانة، مسح التذكير',exact:true}).click();
  const response=await cleared;assert.equal(response.status(),200);assert.equal((await response.json()).nextDue,null);
  await page.getByText('مُسح التذكير.',{exact:true}).waitFor();
  await page.getByLabel('تاريخ آخر تختاره',{exact:true}).fill('1900-01-01');
  await page.getByRole('button',{name:'حفظ التذكير',exact:true}).click();
  await page.getByText('حُفظ تذكير الصيانة.',{exact:true}).waitFor();
  await coverage.checkpoint(page);await page.goto(origin+'/?page=mission');
  await page.getByText('تذكير الصيانة الشخصي مستحق منذ 1900-01-01.',{exact:true}).waitFor();
  await page.getByRole('button',{name:'عرض التذكير',exact:true}).click();
  await page.getByLabel('تاريخ آخر تختاره',{exact:true}).waitFor();
  await page.getByRole('button',{name:'تمت الصيانة، مسح التذكير',exact:true}).click();
  await page.getByText('مُسح التذكير.',{exact:true}).waitFor();
  console.log('PASS Captain private reminder, lost response, reload and clear');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error('Captain reminder browser:',e.message);process.exitCode=1});
