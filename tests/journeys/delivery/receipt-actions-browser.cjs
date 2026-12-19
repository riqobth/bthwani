// Synthetic Customer account with at least one order. No writes.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [origin,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/customer\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await page.goto(origin+'/?account=1');
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByRole('button',{name:'طلباتي',exact:true}).click();
  const receipt=page.getByRole('button',{name:'عرض إيصال الطلب',exact:true}).first();
  await receipt.click();
  const card=page.getByTestId('customer-order-receipt');
  await card.waitFor();
  const url=page.url();
  assert.match(url,/order=[0-9]+/);
  await page.goto(url);
  await card.getByRole('button',{name:'محادثة الطلب',exact:true}).click();
  await card.getByRole('button',{name:'إغلاق محادثة الطلب',exact:true}).waitFor();
  console.log('Direct receipt conversation control passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
