// Synthetic Store read fixtures. No checkout or writes are performed.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [origin,storeId]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/customer\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await page.route(/\/public\/stores\/\d+\/items(?:\?|$)/,async route=>{
   const url=new URL(route.request().url());
   const query=url.searchParams.get('q');
   const after=url.searchParams.get('afterId');
   url.searchParams.delete('q');url.searchParams.delete('afterId');
   const response=await route.fetch({url:url.toString()});
   const original=await response.json();
   assert.ok(original.length);
   const base=original[0];
   let rows=Array.from({length:50},(_,i)=>({
    ...base,id:9001+i,title:'صنف '+String(i+1).padStart(2,'0'),priceMinor:50-i,currency:'YER',stockQty:10,centralStockQty:10,pickupStock:[],
   }));
   if(query)rows=rows.filter(row=>row.title.includes(query));
   if(after!==null)rows=rows.filter(row=>row.id>Number(after)).slice(0,24);
   await route.fulfill({response,json:rows});
  });
  await page.goto(origin+'/store/'+storeId);
  const button=name=>page.getByRole('button',{name,exact:true});
  const offers=page.getByTestId(/^market-offer-/);
  await offers.first().waitFor();
  assert.equal(await offers.count(),24);
  await offers.first().getByText('0.50 YER',{exact:true}).waitFor();
  await button('الصفحة التالية للمنتجات').click();
  await page.getByTestId('market-offer-9025').waitFor();
  await require('../_shared/store-search.cjs').searchStore(page,'صنف 50');
  await page.getByTestId('market-offer-9050').waitFor();
  assert.equal(await offers.count(),1);
  await button('مسح بحث المنتجات').click();
  await button('خيارات العرض').click();
  await button('ترتيب المنتجات').click();
  await button('الأقل سعرًا لكل عملة').click();
  await page.getByTestId('market-offer-9050').waitFor();
  await page.getByText('الأقل سعرًا لكل عملة',{exact:true}).waitFor();
  assert.equal(await offers.first().getAttribute('data-testid'),'market-offer-9050');
  await button('إضافة صنف 50').click();
  await page.getByTestId('market-offer-9050').getByLabel('كمية صنف 50').waitFor();
  assert.equal(await page.getByTestId('market-offer-9050').getByLabel('كمية صنف 50').inputValue(),'1');
  await page.getByRole('button',{name:'تفاصيل صنف 50',exact:true}).click();
  await page.getByRole('button',{name:'إغلاق التفاصيل',exact:true}).waitFor();
  await page.getByRole('button',{name:'إغلاق التفاصيل',exact:true}).click();
  await button('الصفحة التالية للمنتجات').click();
  await page.getByTestId('market-offer-9026').waitFor();
  await button('الصفحة السابقة للمنتجات').click();
  await page.getByTestId('market-offer-9050').waitFor();
  assert.equal(await page.getByLabel('كمية صنف 50').inputValue(),'1');
  console.log('Customer catalogue paging, search, ordering and cart passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
