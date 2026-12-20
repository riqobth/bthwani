// Run against the isolated qualification gateway and synthetic accounts.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

async function main(){
 const [url,merchant,operator,storeId,storeName]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 async function login(role,creds){
  const page=await browser.newPage({viewport:{width:1280,height:900}});
  await serveFixtureRole(page,url,role);
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(creds[0]);
  await page.getByLabel('كلمة المرور').fill(creds[1]);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  return page;
 }
 async function request(page,path){
  const r=await page.request.get(url+path,{headers:{Origin:url}});
  assert.equal(r.status(),200);return r.json();
 }
 try{
  const op=await login('operator',operator);
  await openOperatorSection(op,'الكتالوج المشترك');
  await op.getByRole('button',{name:'إضافة منتج',exact:true}).click();
  await op.getByLabel('اسم المنتج',{exact:true}).fill('حليب الكتالوج الموحد');
  await op.getByLabel('العلامة التجارية',{exact:true}).fill('علامة اختبار');
  await op.getByLabel('اسم المتغير',{exact:true}).fill('لتر');
  await op.getByLabel('الباركود',{exact:true}).fill('00000000000017');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'حليب الكتالوج الموحد'}).waitFor();
  await op.getByRole('dialog').waitFor({state:'hidden'});
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await op.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/operator.png'});
  const m=await login('merchant',merchant);
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'إضافة من الكتالوج المشترك',exact:true}).click();
  await m.getByLabel('اسم المنتج أو الباركود').fill('00000000000017');
  await m.getByRole('button',{name:'بحث في الكتالوج المشترك',exact:true}).click();
  await m.getByRole('button',{name:/حليب الكتالوج الموحد.*لتر/}).click();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await m.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/merchant.png'});
  await m.getByLabel('السعر بالوحدة الصغرى للعملة').fill('125');
  await m.getByLabel('المخزون الأولي').fill('7');
  let requestId;
  await m.route('**/stores/'+storeId+'/shared-catalogue-offers',async route=>{
   requestId=route.request().postDataJSON().requestId;
   const response=await route.fetch();assert.equal(response.status(),200);
   await route.abort('failed');
  },{times:1});
  await m.getByRole('button',{name:'إضافة إلى المتجر',exact:true}).click();
  await m.getByText('لم تتأكد النتيجة. أعد تأكيد العملية نفسها لاستعادة نتيجتها.').waitFor();
  await m.reload();
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'إضافة من الكتالوج المشترك',exact:true}).click();
  let retryId;
  await m.route('**/stores/'+storeId+'/shared-catalogue-offers',async route=>{
   retryId=route.request().postDataJSON().requestId;await route.continue();
  },{times:1});
  const retry=m.waitForResponse(r=>r.url().endsWith('/shared-catalogue-offers')&&r.request().method()==='POST');
  await m.getByRole('button',{name:/إعادة تأكيد إضافة المتغير/}).click();
  assert.equal((await retry).status(),200);
  await m.getByText('حليب الكتالوج الموحد · لتر',{exact:true}).waitFor();
  assert.equal(retryId,requestId);
  const before=await request(m,'/stores/'+storeId+'/items');
  assert.equal(before.filter(x=>x.title==='حليب الكتالوج الموحد · لتر'&&x.priceMinor===125&&x.stockQty===7&&x.sharedVariantId).length,1);
  await op.getByRole('row').filter({hasText:'حليب الكتالوج الموحد'}).getByRole('button',{name:'تعديل المنتج'}).click();
  await op.getByLabel('اسم المنتج',{exact:true}).fill('حليب محدث');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'حليب محدث'}).waitFor();
  const after=await request(m,'/stores/'+storeId+'/items');
  assert.equal(after.filter(x=>x.title==='حليب محدث · لتر'&&x.priceMinor===125&&x.stockQty===7).length,1);
  await op.getByRole('row').filter({hasText:'حليب محدث'}).getByRole('button',{name:'تعديل المتغير'}).click();
  await op.getByLabel('اسم المتغير',{exact:true}).fill('عبوة لتر');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'عبوة لتر'}).waitFor();
  const corrected=await request(m,'/stores/'+storeId+'/items');
  assert.equal(corrected.filter(x=>x.title==='حليب محدث · عبوة لتر'&&x.priceMinor===125&&x.stockQty===7).length,1);
  await op.getByRole('row').filter({hasText:'عبوة لتر'}).getByRole('button',{name:'المتاجر المرتبطة'}).click();
  await op.getByRole('row').filter({hasText:storeName}).waitFor();
  await op.getByRole('dialog').getByRole('button',{name:'إغلاق',exact:true}).last().click();
  await op.getByRole('row').filter({hasText:'عبوة لتر'}).getByRole('button',{name:'إضافة متغير'}).click();
  await op.getByLabel('اسم المتغير',{exact:true}).fill('نصف لتر');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'نصف لتر'}).waitFor();
  const created=await m.request.post(url+'/stores/'+storeId+'/items',{headers:{Origin:url},data:{
   requestId:require('node:crypto').randomUUID(),title:'حليب خاص',unit:'قطعة',priceMinor:240,currency:'YER',stockQty:4,available:true
  }});
  assert.equal(created.status(),200);
  const privateItem=await created.json();
  await m.reload();await openMerchantSection(m,'المنتجات والمخزون',storeName);
  const privateRow=m.getByTestId('catalog-offer-'+privateItem.id);
  await m.getByRole('button',{name:'إجراءات إضافية — حليب خاص',exact:true}).click();
  await m.getByRole('button',{name:'ربط بالكتالوج المشترك',exact:true}).click();
  await privateRow.getByLabel('اسم المنتج أو الباركود').fill('حليب محدث');
  await privateRow.getByRole('button',{name:'بحث في الكتالوج المشترك',exact:true}).click();
  await privateRow.getByRole('button',{name:/حليب محدث.*نصف لتر/}).click();
  await privateRow.getByRole('button',{name:'تأكيد ربط الصنف',exact:true}).click();
  await m.getByText('حليب محدث · نصف لتر',{exact:true}).waitFor();
  const linked=await request(m,'/stores/'+storeId+'/items');
  assert.equal(linked.filter(x=>x.title==='حليب محدث · نصف لتر'&&x.priceMinor===240&&x.stockQty===4&&x.sharedVariantId).length,1);
  console.log('Shared catalogue browser journey passed');
 }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1});
