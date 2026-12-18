// Synthetic Merchant preview only. Input is [url, email, password].
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [url,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/(?:127\.0\.0\.1|merchant\.localhost):[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const context=await browser.newContext({acceptDownloads:true});
  const page=await context.newPage();
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByText('المنتجات والمخزون',{exact:true}).first().click();
  await page.getByRole('button',{name:'اختيار مستند أصناف'}).click();
  const pending=page.waitForEvent('download');
  await page.getByRole('button',{name:'تنزيل أو مشاركة قالب CSV'}).click();
  const download=await pending;
  assert.equal(download.suggestedFilename(),'bthwani-catalog.csv');
  const content=readFileSync(await download.path());
  assert.ok(content.toString('utf8').includes('خبز عربي'));
  const chooserPromise=page.waitForEvent('filechooser');
  await page.getByRole('button',{name:'اختيار ملف الأصناف'}).click();
  const chooser=await chooserPromise;
  await chooser.setFiles({name:'bthwani-catalog.csv',mimeType:'text/csv',buffer:content});
  await page.getByRole('button',{name:/اختيار الصف 1.*خبز عربي/}).click();
  await page.getByRole('button',{name:'تأكيد تعبئة النموذج'}).click();
  assert.equal(await page.getByLabel('اسم المنتج').inputValue(),'خبز عربي');
  assert.equal(await page.getByLabel('الوحدة',{exact:true}).inputValue(),'رغيف');
  console.log('PASS synthetic catalog template download and import');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error(e.message);process.exitCode=1});
