// Synthetic local Customer preview only. Input is [url, email, password, orderId].
// This records one PDF message and deliberately loses its first response.
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [url,email,password,orderId]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/(?:127\.0\.0\.1|customer\.localhost):[0-9]+$/);
 assert.ok(Number.isSafeInteger(orderId)&&orderId>0);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage();
  await page.goto(url);
  await page.getByText('حسابي',{exact:true}).first().click();
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByText('طلباتي',{exact:true}).first().click();
  const card=page.getByTestId('customer-history-order-'+orderId);
  await card.getByRole('button',{name:'محادثة الطلب',exact:true}).click();
  const choose=card.getByRole('button',{name:'اختيار مستند PDF'});
  const chooserPromise=page.waitForEvent('filechooser');
  await choose.click();
  const chooser=await chooserPromise;
  await chooser.setFiles({name:'synthetic.pdf',mimeType:'application/pdf',buffer:Buffer.from('%PDF-1.7 synthetic qualification %%EOF')});
  const path='/orders/'+orderId+'/conversation/messages';
  let attempts=0,command;
  await page.route(u=>u.pathname===path,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   const body=route.request().postDataJSON();
   if(++attempts===1){
    command=body;
    assert.equal((await route.fetch()).status(),200);
    return route.abort();
   }
   assert.deepEqual(body,command);
   return route.continue();
  });
  await card.getByRole('button',{name:'إرسال المستند',exact:true}).click();
  await card.getByRole('button',{name:'إعادة محاولة الرسالة نفسها'}).click();
  const download=page.waitForEvent('download');
  await card.getByRole('button',{name:'تنزيل أو مشاركة المستند'}).first().click();
  assert.equal((await download).suggestedFilename(),'bthwani-order.pdf');
  assert.equal(attempts,2);
  console.log('PASS synthetic private PDF send, exact retry and download');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error(e.message);process.exitCode=1});
