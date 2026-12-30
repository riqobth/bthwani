// Verify the Customer basket notification entry and recovery with synthetic responses.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {page,origin}=await login(browser,'customer');
  const reminder={id:19201,requestId:'10000000-0000-4000-8000-000000019201',
   items:[{storeId:1,itemId:1,quantity:1}],state:'delivered',createdAt:'2026-12-29T10:00:00Z',
   dueAt:'2026-12-29T11:00:00Z',deliveredAt:'2026-12-29T11:00:01Z',read:false};
  let reads=0;
  await page.route(/\/me\/basket-reminder\/history(?:\?|$)/,route=>route.fulfill({json:{items:[reminder],more:false}}));
  await page.route(/\/me\/basket-reminder\/19201\/read(?:\?|$)/,route=>{
   reads++;
   if(reads===1)return route.fulfill({status:503,json:{}});
   reminder.read=true;
   return route.fulfill({json:reminder});
  });
  await page.goto(origin);
  await page.getByRole('button',{name:/^الإشعارات(?:[، (]|$)/}).first().click({timeout:60000});
  const center=page.getByTestId('customer-notification-center');
  await center.waitFor({timeout:60000});
  const history=center.getByTestId('basket-reminder-history');
  const open=history.getByRole('button',{name:/فتح السلة المذكّرة/});
  await open.waitFor({timeout:30000});
  await audit(page,history);
  await open.click();
  await history.getByRole('alert').waitFor();
  await open.click();
  await page.getByTestId('basket-reminder-restore').waitFor({timeout:30000});
  assert.equal(reads,2);
  await page.getByRole('button',{name:'إغلاق المراجعة'}).click();
  await center.waitFor({timeout:30000});
  await history.getByText('مقروء',{exact:true}).waitFor();
  console.log('PASS basket notification read failure, retry, restore, return, RTL and axe (synthetic responses)');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
