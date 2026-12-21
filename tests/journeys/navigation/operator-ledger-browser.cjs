const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
// Read-only synthetic Operator workspace.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [url,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/operator\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:1200,height:850}});
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const search=page.getByLabel('البحث في الأقسام والمتاجر والحملات وحالات الدعم');
  await search.fill('ادارة التجار');
  await page.locator('.ant-select-item-option-content').getByText('حسابات التجار',{exact:true}).click();
  await page.getByRole('heading',{name:'حسابات التجار',exact:true}).waitFor();
  await search.fill('١٢');
  await page.getByText('فتح حالة الدعم #12',{exact:true}).waitFor();
  await search.fill('');
  await openOperatorSection(page,'دفتر الأستاذ');
  for(const label of ['البحث في طلبات التسوية المحمّلة','البحث في الحسابات المحمّلة','البحث في القيود المحمّلة']){
   const input=page.getByLabel(label,{exact:true});
   await input.fill('no-matching-record-xyz');
   assert.equal(await input.inputValue(),'no-matching-record-xyz');
   await input.fill('');
  }
  console.log('Operator ledger search controls passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
