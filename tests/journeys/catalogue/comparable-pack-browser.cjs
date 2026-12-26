const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');

async function run(){
 const [origin,storeId,itemId,largerId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await serveFixtureRole(page,origin,'customer');
  await coverage.start(page,'customer',origin);
  await page.goto(origin+'/store/'+storeId);
  await require('../_shared/store-search.cjs').searchStore(page,'أرز المقارنة');
  const card=page.getByTestId('market-offer-'+itemId);
  await card.getByText('سعر المقارنة لكل كغ · 10.00 YER',{exact:true}).waitFor();
  await card.getByText('3.00 YER',{exact:true}).waitFor();
  await card.getByRole('button',{name:/^تفاصيل أرز المقارنة/}).click();
  await page.getByText('سعر المقارنة لكل كغ · 10.00 YER',{exact:true}).last().waitFor();
  assert.equal(await page.getByText('سعر المقارنة لكل كغ · 10.00 YER',{exact:true}).count(),2);
  await page.keyboard.press('Escape');
  await page.getByRole('button',{name:'خيارات العرض',exact:true}).click();
  await page.getByRole('button',{name:'ترتيب المنتجات',exact:true}).click();
  await page.getByRole('button',{name:'سعر المقارنة حسب الوحدة والعملة',exact:true}).click();
  await page.waitForFunction(([first,second])=>{
   const ids=[...document.querySelectorAll('[data-testid^="market-offer-"]')].map(node=>node.getAttribute('data-testid'));
   return ids[0]==='market-offer-'+first&&ids[1]==='market-offer-'+second;
  },[largerId,itemId]);
  const ids=await page.getByTestId(/^market-offer-/).evaluateAll(nodes=>nodes.map(node=>node.getAttribute('data-testid')));
  assert.deepEqual(ids,['market-offer-'+largerId,'market-offer-'+itemId]);
  console.log('PASS Customer sees exact comparison and sale price in card and details');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
}
run().catch(error=>{console.error(error);process.exitCode=1});
