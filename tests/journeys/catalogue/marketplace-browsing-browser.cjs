// Synthetic public Store reads. No checkout or writes.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [origin]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/customer\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await page.route(/\/public\/stores(?:\?|$)/,async route=>{
   const response=await route.fetch();
   const original=await response.json();
   assert.ok(original.length);
   await route.fulfill({response,json:Array.from({length:25},(_,i)=>({
    ...original[0],id:9001+i,name:'متجر '+String(i+1).padStart(2,'0'),
   }))});
  });
  await page.goto(origin+'/?browse=1');
  const cards=page.getByTestId(/^market-store-/);
  const button=name=>page.getByRole('button',{name,exact:true});
  await cards.first().waitFor();
  assert.equal(await cards.count(),12);
  await button('الصفحة التالية للمتاجر').click();
  await page.getByTestId('market-store-9013').waitFor();
  await page.getByLabel('البحث في المتاجر').fill('متجر 25');
  await page.getByTestId('market-store-9025').waitFor();
  assert.equal(await cards.count(),1);
  await page.getByLabel('البحث في المتاجر').fill('');
  await page.getByTestId('market-store-9001').waitFor();
  await button('حسب الاسم').click();
  await button('الصفحة التالية للمتاجر').click();
  await button('المتاح أولاً').click();
  await cards.first().waitFor();
  assert.equal(await cards.count(),12);
  console.log('Marketplace paging, search reset and ordering passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
