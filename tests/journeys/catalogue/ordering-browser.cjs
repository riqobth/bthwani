// Read-only synthetic Merchant preview. Credentials arrive on stdin.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
async function run(){
 const [url,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/merchant\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await page.route('**/stores/*/items',async route=>{
   if(route.request().method()!=='GET')return route.continue();
   const response=await route.fetch();
   const rows=await response.json();
   assert.ok(rows.length,'Use a synthetic Store with at least one offer');
   const base=rows[0];
   await route.fulfill({response,json:[
    {...base,id:9001,title:'تمر',stockQty:8},
    {...base,id:9002,title:'أرز',stockQty:4},
    {...base,id:9003,title:'خبز',stockQty:1},
   ]});
  });
  await page.route('**/stores/*/gtin/*',route=>route.fulfill({json:{itemIds:[9001]}}));
  await page.route('**/stores/*/items/*/stock',route=>route.fulfill({status:503,json:{}}));
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await openMerchantSection(page,'المنتجات والمخزون');
  const button=name=>page.getByRole('button',{name,exact:true});
  await button('ترتيب الكتالوج').click();
  await button('حسب الاسم').click();
  const offers=page.getByTestId(/^catalog-offer-/);
  await offers.first().waitFor();
  const verifyIds=async expected=>{
   await page.waitForFunction(ids=>JSON.stringify([...document.querySelectorAll('[data-testid^="catalog-offer-"]')]
    .map(node=>node.getAttribute('data-testid')))===JSON.stringify(ids),expected);
  };
  await verifyIds(['catalog-offer-9002','catalog-offer-9001','catalog-offer-9003']);
  await button('ترتيب الكتالوج').click();
  assert.equal(await button('حسب الاسم').getAttribute('aria-pressed'),'true');
  await button('الأقل مخزونًا أولًا').click();
  await verifyIds(['catalog-offer-9003','catalog-offer-9002','catalog-offer-9001']);
  await page.getByLabel('البحث في الكتالوج').fill('خبز');
  await verifyIds(['catalog-offer-9003']);
  await button('البحث بباركود المنتج').click();
  await page.getByLabel('باركود المنتج').fill('4006381333931');
  await button('بحث في المتجر').click();
  await button('عرض مخزون تمر').click();
  await verifyIds(['catalog-offer-9003','catalog-offer-9002','catalog-offer-9001']);
  assert.equal(await page.getByLabel('البحث في الكتالوج').inputValue(),'');
  await button('ترتيب الكتالوج').click();
  assert.equal(await button('الأقل مخزونًا أولًا').getAttribute('aria-pressed'),'true');
  await button('الترتيب الأصلي').click();
  console.log('Merchant catalogue ordering controls passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
