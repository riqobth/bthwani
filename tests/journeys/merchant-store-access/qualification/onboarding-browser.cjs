const { chromium }=require('playwright');
const { readFileSync }=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [url,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await chromium.launch({headless:true,chromiumSandbox:true});
 try{
  const context=await browser.newContext();
  const page=await context.newPage();
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByText('إنشاء حساب جديد',{exact:true}).click();
  await page.getByText('إكمال إنشاء الحساب',{exact:true}).waitFor();
  assert.equal((await context.request.get(url+'/me')).status(),404);
  await page.getByText('إكمال إنشاء الحساب',{exact:true}).click();
  await page.getByText('إرسال طلب الانضمام كتاجر',{exact:true}).waitFor();
  const response=await context.request.get(url+'/me');
  assert.equal(response.status(),200);
  const person=await response.json();
  assert.equal(person.merchantState,'none');
  assert.equal(person.captainState,'none');
  assert.equal(person.isOperator,false);
  await page.getByText('إرسال طلب الانضمام كتاجر',{exact:true}).click();
  const pending=page.getByText('طلب الانضمام قيد المراجعة.',{exact:false});
  await pending.waitFor();
  assert.deepEqual(await (await context.request.get(url+'/me')).json(),{...person,merchantState:'pending'});
  assert.equal(await page.getByText('إنشاء مسودة',{exact:true}).count(),0);
  await page.reload();
  await pending.waitFor();
  await page.getByText('تسجيل الخروج',{exact:true}).click();
  await page.getByLabel('البريد الإلكتروني').waitFor();
  assert.equal((await context.request.get(url+'/me')).status(),401);
  console.log('PASS sandboxed Merchant self-service UI, explicit enrollment, pending role readback and logout');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error(e.name,e.message.split('\n')[0]);process.exitCode=1});
