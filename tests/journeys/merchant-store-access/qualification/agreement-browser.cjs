const { launchBrowser } = require('./browser-launch.cjs');
const { readFileSync } = require('node:fs');
const assert = require('node:assert/strict');

async function verify(){
 const [url,email,password,storeName,versionId]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const context=await browser.newContext({viewport:{width:430,height:850}});
  const page=await context.newPage();
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByText(storeName,{exact:true}).first().click();
  await page.getByRole('button',{name:'عرض الاتفاقيات',exact:true}).click();
  await page.getByText('النسخة: '+versionId,{exact:true}).waitFor();
  await page.getByText('العمولة: 4.00% من إجمالي الطلب — YER',{exact:true}).waitFor();
  await page.getByRole('button',{name:'الموافقة على هذه النسخة',exact:true}).click();
  await page.getByText('تأكيد الموافقة على هذه النسخة التجريبية بالضبط.',{exact:true}).waitFor();
  const requests=[];
  page.on('request',r=>{if(r.method()==='POST'&&new URL(r.url()).pathname.endsWith('/consent'))requests.push(new URL(r.url()).pathname);});
  await page.getByRole('button',{name:'تأكيد الموافقة التجريبية',exact:true}).click();
  await page.getByText('تم تسجيل الموافقة · لم تراجع · غير مفعلة',{exact:true}).waitFor();
  assert.equal(requests.length,1);
  assert.ok(requests[0].endsWith('/'+versionId+'/consent'));
  await page.reload();
  await page.getByText(storeName,{exact:true}).first().click();
  await page.getByRole('button',{name:'عرض الاتفاقيات',exact:true}).click();
  await page.getByText('تم تسجيل الموافقة · لم تراجع · غير مفعلة',{exact:true}).waitFor();
  console.log('PASS Merchant agreement consent confirmation and durable readback without activation');
 }finally{await browser.close()}
}
verify().catch(error=>{console.error(error.name,error.message.split('\n')[0]);process.exitCode=1});
