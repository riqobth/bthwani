const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
// Synthetic Customer history. No writes.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
async function run(){
 const fixture=process.argv[2]==='--fixture';
 const [origin,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,fixture?/^http:\/\/127\.0\.0\.1:[0-9]+$/:/^http:\/\/customer\.localhost:[0-9]+$/);
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  if(fixture)await serveFixtureRole(page,origin,'customer');
  await coverage.start(page,'customer',origin);
  await page.goto(origin+'/?account=1');
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByRole('button',{name:'طلباتي',exact:true}).click();
  const cards=page.getByTestId(/^customer-history-order-/);
  await cards.first().waitFor();
  const cardId=await cards.first().getAttribute('data-testid');
  const id=cardId.match(/[0-9]+$/)[0];
  const search=page.getByLabel('البحث في طلبات الصفحة',{exact:true});
  await search.fill('لا يوجد طلب بهذا الاسم 987654321');
  await page.getByText('لا توجد طلبات مطابقة في هذه الصفحة.',{exact:true}).waitFor();
  await search.fill(id.replace(/[0-9]/g,d=>'٠١٢٣٤٥٦٧٨٩'[Number(d)]));
  await page.getByTestId(cardId).waitFor();
  await page.getByRole('button',{name:'مسح بحث الطلبات',exact:true}).click();
  await page.getByTestId(cardId).waitFor();
  const lookup=page.getByLabel('رقم الطلب',{exact:true});
  await lookup.fill(id);
  await lookup.press('Enter');
  await page.waitForURL(url=>url.searchParams.get('order')===id);
  const receiptCard=page.getByTestId('customer-order-receipt');
  await receiptCard.getByText('طلب رقم '+id,{exact:true}).waitFor();
  const downloading=page.waitForEvent('download');
  await receiptCard.getByRole('button',{name:'تنزيل أو مشاركة ملخص الطلب',exact:true}).click();
  const download=await downloading;
  assert.equal(download.suggestedFilename(),'bthwani-order-'+id+'.txt');
  let summary='';
  for await(const chunk of await download.createReadStream())summary+=chunk.toString('utf8');
  assert.ok(summary.includes('ملخص الطلب رقم '+id)&&summary.includes('إجمالي الطلب:'));
  assert.ok(!summary.includes('عنوان التوصيل:'));
  console.log('Customer order page search passed');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
run().catch(e=>{console.error(e);process.exitCode=1});
