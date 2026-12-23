const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

(async()=>{
 const [origin,[email,password],activeId,offerId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(),coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await serveFixtureRole(page,origin,'captain');
  await coverage.start(page,'captain',origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByText('طلب رقم '+activeId,{exact:true}).waitFor();
  await page.getByText('طلب رقم '+offerId,{exact:true}).waitFor();
  await page.getByText('أكمل المهمة الجارية أو اتركها قبل قبول عرض آخر.',{exact:true}).waitFor();
  assert.equal(await page.getByRole('button',{name:'قبول المهمة',exact:true}).isDisabled(),true);
  console.log('PASS Captain sees active assignment and blocked competing offer');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
})().catch(error=>{console.error(error.message);process.exitCode=1;});
