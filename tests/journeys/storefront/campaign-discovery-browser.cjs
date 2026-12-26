// Synthetic, read-only public campaign discovery.
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const origin='http://customer.localhost:'+(process.env.BTHWANI_PREVIEW_PORT||'60279');
const campaign={id:41,storeId:789,storeName:'متجر الاختبار',title:'عرض التمر',code:'DATES10',
 endsAt:new Date(Date.now()+3600000).toISOString()};
const detail={...campaign,startsAt:new Date(Date.now()-3600000).toISOString(),
 discountType:'percent_bps',discountValue:1000,currency:null,minSubtotalMinor:0};
async function run(){
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  let reads=0;
  await page.route('**/public/marketing/campaigns',r=>r.fulfill({json:[campaign]}));
  await page.route('**/public/stores/789/marketing/campaigns/41?*',r=>
   r.fulfill(++reads===1?{status:503,json:{error:'unavailable'}}:{json:detail}));
  await page.route('**/public/marketing/campaigns/page*',r=>r.fulfill({json:{items:[detail],nextBefore:null}}));
  await page.goto(origin);
  const strip=page.getByTestId('customer-promo-campaigns-strip');
  await strip.getByRole('button',{name:'عرض التمر · متجر الاختبار'}).click();
  await strip.getByText('العرض غير متاح أو تعذّر تحديثه.',{exact:true}).waitFor();
  await strip.getByRole('button',{name:'إعادة محاولة تحديث العرض'}).click();
  await strip.getByRole('button',{name:'زيارة المتجر'}).waitFor();
  assert.ok(reads>=2);
  await strip.getByRole('button',{name:'زيارة المتجر'}).click();
  await page.waitForURL(url=>url.pathname==='/store/789'&&url.searchParams.get('campaign')==='41');
  await page.goBack();
  await strip.waitFor();
  await strip.getByRole('button',{name:'جميع العروض المروّجة'}).click();
  await page.getByText('جميع العروض المروّجة',{exact:true}).first().waitFor();
  await page.getByTestId('marketing-campaign-41').waitFor();
  await page.getByRole('button',{name:'العودة إلى السوق'}).click();
  await strip.waitFor();
  console.log('PASS campaign strip, failed detail retry, all offers and return');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e.stack||e);process.exitCode=1});
