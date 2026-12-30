// Verify shared notification navigation with controlled stale and failed reads.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  for(const role of ['customer','merchant']){
   const {page,origin}=await login(browser,role);
   let available=true,status=404,reads=0;
   const stamp='2026-12-30T10:00:00Z';
   const notice={id:19,orderId:4,storeId:1,kind:role==='customer'?'pickup_ready':'store_reminder',
    policyVersion:role==='customer'?null:1,dueAt:stamp,createdAt:stamp,read:true};
   await page.route(/\/order-attention-notifications(?:\/|\?|$)/,async route=>{
    const req=route.request(),url=new URL(req.url());
    const match=url.pathname.match(/^\/stores\/(\d+)\/order-attention-notifications/);
    if(match)notice.storeId=Number(match[1]);
    if(req.method()==='POST'){
     reads++;
     if(status===404)available=false;
     return route.fulfill({status,contentType:'application/json',body:JSON.stringify(status===200?notice:{})});
    }
    return route.fulfill({status:200,contentType:'application/json',body:JSON.stringify({items:available?[notice]:[],more:false})});
   });
   await page.goto(role==='customer'?origin+'/?orders=1':origin);
   if(role==='merchant')await page.getByRole('button',{name:/^الإشعارات(?:[، (]|$)/}).first().click({timeout:60000});
   const panel=page.getByTestId('order-attention-notifications');
   await panel.getByRole('button',{name:'سجل إشعارات متابعة الطلبات'}).click({timeout:60000});
   const item=panel.getByRole('button',{name:/طلب رقم 4/});
   await item.waitFor({timeout:30000});await audit(page,panel);
   await item.click();
   await panel.getByText('لم يعد إشعار المتابعة متاحًا لهذا الحساب أو الطلب. حدّث السجل للتحقق.').waitFor();
   assert.equal(reads,1);
   await item.waitFor({state:'hidden'});
   if(role==='customer')assert.equal(await page.getByTestId('customer-order-receipt').count(),0);
   available=true;status=503;
   await panel.getByRole('button',{name:'تحديث السجل'}).click();
   await item.waitFor();await item.click();
   await panel.getByText('تعذّر تأكيد قراءة الإشعار. أعد المحاولة لفتح الطلب.').waitFor();
   assert.equal(reads,2);
   status=200;await item.click();
   if(role==='customer')await page.getByTestId('customer-order-receipt').waitFor({timeout:30000});
   else await panel.waitFor({state:'hidden',timeout:30000});
   assert.equal(reads,3);
   await page.context().close();
  }
  console.log('PASS Customer and Merchant read-notification reauthorization, denial, retry, navigation, RTL and axe (mocked notification responses)');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
