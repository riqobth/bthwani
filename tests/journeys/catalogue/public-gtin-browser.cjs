const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');

async function run(){
 const [origin,storeId,itemId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await serveFixtureRole(page,origin,'customer');
  await coverage.start(page,'customer',origin);
  await page.goto(origin+'/store/'+storeId);
  const field=page.getByLabel('البحث في منتجات المتجر',{exact:true});
  const response=page.waitForResponse(r=>new URL(r.url()).searchParams.get('q')==='٠٠٠٠٠٠٠٠٠٠٠٠١٧');
  await field.fill('٠٠٠٠٠٠٠٠٠٠٠٠١٧');
  assert.equal((await response).status(),200);
  await page.getByTestId('market-offer-'+itemId).waitFor();
  assert.equal(await page.getByTestId(/^market-offer-/).count(),1);
  await field.fill('00000000000024');
  await page.getByTestId('market-offer-'+itemId).waitFor({state:'hidden'});
  console.log('Published barcode search passed with Arabic digits and unmatched code');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
run().catch(e=>{console.error(e);process.exitCode=1});
