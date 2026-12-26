const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
async function run(){
 const [origin,storeId,itemId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(),coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await serveFixtureRole(page,origin,'customer');
  await coverage.start(page,'customer',origin);
  await page.goto(origin+'/store/'+storeId);
  await page.getByTestId(/^market-offer-/).first().waitFor();
  let fail=true;
  await page.route(url=>url.pathname===`/public/stores/${storeId}/items`&&
   !url.searchParams.has('afterId')&&!url.searchParams.has('q'),async route=>{
   if(fail){fail=false;await route.abort('failed')}else await route.continue();
  });
  await page.getByRole('button',{name:'خيارات العرض',exact:true}).click();
  await page.getByRole('button',{name:'تصفح حسب التصنيف',exact:true}).click();
  await page.getByText('تعذر تحميل التصنيفات.',{exact:true}).waitFor();
  await page.getByRole('button',{name:'إعادة تحميل التصنيفات',exact:true}).click();
  await page.getByRole('button',{name:'حبوب التصفح',exact:true}).click();
  const item=page.getByTestId('market-offer-'+itemId);
  await item.waitFor();
  if(await page.getByTestId(/^market-offer-/).count()!==1)throw new Error('Category must contain only its assigned offer');
  await page.getByRole('button',{name:'كل المنتجات',exact:true}).click();
  await item.waitFor({state:'hidden'});
  await require('../_shared/store-search.cjs').searchStore(page,'حبوب خاصة');
  await item.waitFor();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)
   await page.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/customer-categories.png'});
  await coverage.checkpoint(page);
  console.log('Customer category filtering, Arabic alias search and retry passed');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
run().catch(e=>{console.error(e);process.exitCode=1});
