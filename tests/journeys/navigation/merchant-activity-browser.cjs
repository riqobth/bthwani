// Read-only synthetic Merchant workspace.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [origin,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/merchant\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await page.goto(origin);
  assert.equal((await page.request.get(origin+'/stores/9007199254740991/order-activity')).status(),401);
  const first=page.waitForResponse(r=>r.request().method()==='GET'&&/\/stores\/\d+\/order-activity$/.test(new URL(r.url()).pathname));
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const response=await first;
  assert.equal(response.status(),200);
  const activity=await response.json();
  assert.equal(Date.parse(activity.until)-Date.parse(activity.from),604800000);
  const total=Object.values(activity.counts).reduce((a,b)=>a+b,0);
  await page.getByText('إجمالي الطلبات '+total,{exact:true}).waitFor();
  const refresh=page.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/order-activity'));
  await page.getByRole('button',{name:'تحديث نشاط الطلبات',exact:true}).click();
  assert.equal((await refresh).status(),200);
  assert.equal((await page.request.get(origin+'/stores/9007199254740991/order-activity')).status(),404);
  console.log('Merchant authorized activity and refresh passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
