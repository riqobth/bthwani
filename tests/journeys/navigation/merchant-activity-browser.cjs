// Read-only synthetic Merchant workspace.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
async function run(){
 const fixture=process.argv[2]==='--fixture';
 const [origin,email,password,storeName,storeId]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,fixture?/^http:\/\/127\.0\.0\.1:[0-9]+$/:/^http:\/\/merchant\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  if(fixture)await serveFixtureRole(page,origin,'merchant');
  await page.goto(origin);
  assert.equal((await page.request.get(origin+'/stores/9007199254740991/order-activity')).status(),401);
  const first=page.waitForResponse(r=>r.request().method()==='GET'&&
   (storeId?new URL(r.url()).pathname==='/stores/'+storeId+'/order-activity':/\/stores\/\d+\/order-activity$/.test(new URL(r.url()).pathname)));
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  if(fixture)await openMerchantSection(page,'نظرة عامة',storeName);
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
