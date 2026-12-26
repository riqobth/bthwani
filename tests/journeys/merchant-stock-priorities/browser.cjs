const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
(async()=>{
 const {credentials,store,foreign,items}=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await page.goto('http://merchant.localhost:60279');
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
  const button=name=>page.getByRole('button',{name,exact:true});
  await button('دخول').click();
  await button('تغيير المتجر').waitFor({timeout:30000});
  await button('تغيير المتجر').click();
  await button('متجر أولويات المخزون').click();
  await button('تغيير المتجر').getByText('متجر أولويات المخزون',{exact:true}).waitFor({timeout:30000});
  await button('نظرة عامة').click();
  const response=page.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+store+'/stock-priorities'&&r.status()===200);
  await button('تحديث أداء المتجر').click();
  const read=await response;
  const data=await read.json();
  assert.deepEqual(data.priorities.map(x=>[x.itemId,x.attention,x.stockQty,x.orderCount]),
   [[items[1],'empty',0,2],[items[0],'low',2,3]]);
  const section=page.getByTestId('merchant-stock-priorities');
  await section.getByText('ماء الأولويات · زجاجة',{exact:true}).waitFor();
  await section.getByText('ورد في 2 طلب مكتمل خلال الفترة.',{exact:true}).waitFor();
  if(process.env.BTHWANI_STOCK_SCREENSHOT){
   await section.scrollIntoViewIfNeeded();
   await page.screenshot({path:process.env.BTHWANI_STOCK_SCREENSHOT});
  }
  const headers=await read.request().allHeaders();
  const denied=await page.request.get(new URL('/stores/'+foreign+'/stock-priorities?days=7',read.url()).toString(),{headers});
  assert.ok([403,404].includes(denied.status()),'foreign Store must be denied');
  for(const width of [320,390,1100]){
   await page.setViewportSize({width,height:844});
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
  }
  const period=page.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+store+'/stock-priorities'&&
   new URL(r.url()).searchParams.get('days')==='30'&&r.status()===200);
  await button('آخر 30 يومًا').click();await period;
  const performance=page.getByTestId('merchant-store-performance');
  await performance.getByRole('button',{name:'طلبات المتجر السابقة',exact:true}).click();
  await page.getByText(/طلب #899880003/).waitFor({timeout:30000});
  await button('نظرة عامة').click();
  await performance.getByRole('button',{name:'كل طلبات المتجر',exact:true}).click();
  await button('كل طلبات المتجر').waitFor({timeout:30000});
  await button('نظرة عامة').click();
  await section.getByRole('button',{name:'عرض مخزون ماء الأولويات',exact:true}).click();
  await page.getByTestId('catalog-offer-'+items[1]).waitFor({timeout:30000});
  console.log('PASS scoped stock priorities, period, responsive view and existing stock action');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
