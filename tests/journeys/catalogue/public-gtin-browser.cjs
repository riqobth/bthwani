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
  await page.getByRole('button',{name:'البحث في المنتجات',exact:true}).click();
  const dialog=page.getByTestId('store-product-search');
  const field=dialog.getByLabel('عبارة بحث منتجات المتجر',{exact:true});
  const response=page.waitForResponse(r=>new URL(r.url()).searchParams.get('q')==='٠٠٠٠٠٠٠٠٠٠٠٠١٧');
  await field.fill('٠٠٠٠٠٠٠٠٠٠٠٠١٧');
  assert.equal((await response).status(),200);
  await dialog.getByRole('button',{name:'عرض النتائج في المتجر',exact:true}).click();
  await page.getByTestId('market-offer-'+itemId).waitFor();
  assert.equal(await page.getByTestId(/^market-offer-/).count(),1);
  await require('../_shared/store-search.cjs').searchStore(page,'00000000000024');
  await page.getByTestId('market-offer-'+itemId).waitFor({state:'hidden'});
  await page.goto(origin+'/');
  assert.equal(await page.getByRole('button',{name:'البحث بالباركود',exact:true}).count(),0);
  await page.goto(origin+'/?browse=1&search=1');
  await page.getByRole('button',{name:'البحث بالباركود',exact:true}).click();
  const barcode=page.getByLabel('باركود المنتج',{exact:true});
  await barcode.fill('٠٠٠٠٠٠٠٠٠٠٠٠١٧');
  const search=page.getByRole('button',{name:'البحث عن عروض الباركود',exact:true});
  await page.route('**/public/marketplace-items?**',route=>route.fulfill({status:503,body:'{}'}));
  await search.click();
  await page.getByText('تعذر البحث عن العروض.',{exact:true}).waitFor();
  await page.unroute('**/public/marketplace-items?**');
  // Add a second comparable page result for the presentation check only.
  await page.route('**/public/marketplace-items?**',async route=>{
   const response=await route.fetch(),offers=await response.json();
   assert.equal(offers.length,1);
   const first=offers[0];
   await route.fulfill({response,json:[first,{...first,id:first.id+1000000,storeId:first.storeId+1000000,priceMinor:first.priceMinor+1}]});
  },{times:1});
  await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
  const open=page.getByRole('button',{name:'فتح المتجر',exact:true}).first();
  await open.waitFor();
  const quantity=page.getByLabel('الكمية للمقارنة',{exact:true});
  await quantity.fill('٢');
  await page.getByText('أقل سعر في هذه الصفحة للوحدة والعملة نفسيهما',{exact:true}).waitFor();
  assert.equal(await page.getByText('أقل سعر في هذه الصفحة للوحدة والعملة نفسيهما',{exact:true}).count(),1);
  await page.getByRole('button',{name:'YER',exact:true}).click();
  const budget=page.getByLabel('ميزانية مقارنة الباركود',{exact:true});
  await budget.fill('4');
  await page.getByText('تتجاوز الميزانية',{exact:true}).first().waitFor();
  await budget.fill('5');
  await page.getByText('ضمن الميزانية',{exact:true}).first().waitFor();
  await quantity.fill('11');
  await page.getByText('الكمية المطلوبة تتجاوز المتاح المعلن.',{exact:true}).first().waitFor();
  assert.equal(await page.getByText('أقل سعر في هذه الصفحة للوحدة والعملة نفسيهما',{exact:true}).count(),0);
  assert.equal(await page.getByText('ضمن الميزانية',{exact:true}).count(),0);
  await quantity.fill('2');
  await open.click();
  await page.getByRole('button',{name:'البحث في المنتجات',exact:true}).click();
  const storeSearch=page.getByTestId('store-product-search').getByLabel('عبارة بحث منتجات المتجر',{exact:true});
  await storeSearch.waitFor();
  assert.equal(await storeSearch.inputValue(),'00000000000017');
  await page.getByRole('button',{name:'إغلاق البحث',exact:true}).click();
  const add=page.getByRole('button',{name:'إضافة الكمية المقارنة إلى السلة',exact:true});
  await add.waitFor();
  await page.getByText('الكمية التي قارنتها · 2',{exact:true}).waitFor();
  await page.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
  await page.getByText('السلة فارغة. أضف منتجًا لمراجعة فاتورتك.',{exact:true}).waitFor();
  await page.getByRole('button',{name:'إغلاق الفاتورة',exact:true}).click();
  await add.click();
  // Repeated explicit additions preserve the existing quantity and stop at stock.
  for(let n=0;n<4;n++)await add.click();
  await page.waitForFunction(()=>{
   const button=[...document.querySelectorAll('button,[role="button"]')]
    .find(node=>node.textContent.trim()==='إضافة الكمية المقارنة إلى السلة');
   return button?.getAttribute('aria-disabled')==='true'||button?.disabled===true;
  });
  assert.equal(await add.isDisabled(),true);
  await page.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
  await page.getByText('تأكيد الطلب',{exact:true}).first().waitFor();
  await page.getByRole('button',{name:'إغلاق الفاتورة',exact:true}).click();
  console.log('Published barcode search and marketplace retry/navigation passed');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
run().catch(e=>{console.error(e);process.exitCode=1});
