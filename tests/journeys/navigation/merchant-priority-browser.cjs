// Read-only synthetic Merchant workspace.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
async function run(){
 const [url,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/merchant\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await openMerchantSection(page,'الطلبات');
  const priority=page.getByRole('button',{name:'الأولوية في الصفحة',exact:true});
  assert.equal(await priority.getAttribute('aria-pressed'),'true');
  await priority.click();
  assert.equal(await priority.getAttribute('aria-pressed'),'false');
  await priority.click();
  assert.equal(await priority.getAttribute('aria-pressed'),'true');
  console.log('Merchant order priority control passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
