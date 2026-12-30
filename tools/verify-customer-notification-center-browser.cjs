// Verify the Customer bell and existing notification destinations in the local profile.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {page,origin}=await login(browser,'customer');
  const stamp='2026-12-30T10:00:00Z';
  const notice={id:19,orderId:4,storeId:1,kind:'pickup_ready',policyVersion:null,dueAt:stamp,createdAt:stamp,read:false};
  let reads=0;
  await page.route(/\/me\/order-attention-notifications(?:\/|\?|$)/,async route=>{
   if(route.request().method()==='POST'){reads++;notice.read=true;return route.fulfill({json:notice})}
   return route.fulfill({json:{items:[notice],more:false}});
  });
  await page.goto(origin);
  await page.getByRole('button',{name:/^الإشعارات(?:[، (]|$)/}).first().click({timeout:60000});
  const center=page.getByTestId('customer-notification-center');
  await center.waitFor({timeout:60000});
  await center.getByTestId('inquiry-notification-history').waitFor();
  await center.getByText('إشعارات الدعم',{exact:true}).waitFor();
  await center.getByRole('button',{name:'كل حالات الدعم'}).waitFor();
  const panel=center.getByTestId('order-attention-notifications');
  await panel.getByRole('button',{name:/طلب رقم 4/}).waitFor();
  await audit(page,panel);
  await panel.getByRole('button',{name:/طلب رقم 4/}).click();
  await page.getByTestId('customer-order-receipt').waitFor({timeout:30000});
  assert.equal(reads,1);
  await page.getByRole('button',{name:'العودة إلى الإشعارات'}).click();
  await center.waitFor({timeout:30000});
  console.log('PASS Customer bell, order and inquiry entry points, authorized navigation, RTL and axe (mocked order notification)');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
