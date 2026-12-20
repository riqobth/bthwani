// Run against the isolated qualification gateway and synthetic accounts.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

async function main(){
 const [url,merchant,operator,storeId,storeName,legacyId]=JSON.parse(readFileSync(0,'utf8'));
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
  await openOperatorSection(op,'كتالوج المنتجات');
  await op.getByRole('button',{name:'إضافة منتج',exact:true}).click();
  await op.getByLabel('اسم المنتج',{exact:true}).fill('حليب الكتالوج الموحد');
  await op.getByLabel('العلامة التجارية',{exact:true}).fill('علامة اختبار');
  await op.getByLabel('اسم المتغير',{exact:true}).fill('لتر');
  await op.getByLabel('الباركود',{exact:true}).fill('00000000000017');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'حليب الكتالوج الموحد'}).waitFor();
  await op.getByRole('dialog').waitFor({state:'hidden'});
  await op.getByRole('button',{name:'إضافة منتج',exact:true}).click();
  await op.getByLabel('اسم المنتج',{exact:true}).fill('منتج آخر');
  await op.getByLabel('اسم المتغير',{exact:true}).fill('عبوة');
  await op.getByLabel('الباركود',{exact:true}).fill('00000000000017');
  await op.getByRole('button',{name:'مراجعة المطابقات',exact:true}).click();
  await op.getByText('باركود مستخدم',{exact:true}).waitFor();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await op.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/operator-review.png'});
  await op.getByLabel('الباركود',{exact:true}).fill('');
  await op.getByText('باركود مستخدم',{exact:true}).waitFor({state:'hidden'});
  await op.getByRole('button',{name:'إلغاء',exact:true}).click();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await op.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/operator.png'});
  const m=await login('merchant',merchant);
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
  await m.getByLabel('اسم المنتج أو الباركود').fill('00000000000017');
  await m.getByRole('button',{name:'بحث في الكتالوج',exact:true}).click();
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
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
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
  await op.getByRole('row').filter({hasText:'عبوة لتر'}).getByRole('button',{name:'صورة المتغير'}).click();
  await op.getByRole('dialog').locator('input[type=file]').setInputFiles({name:'sample.png',mimeType:'image/png',
   buffer:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEUlEQVR4nGP4z8AARGDiPwMAHfAD/aAzCYkAAAAASUVORK5CYII=','base64')});
  const imageResponse=op.waitForResponse(r=>r.url().includes('/operator/catalogue/variants/')&&r.url().endsWith('/image')&&r.request().method()==='PUT');
  await op.getByRole('button',{name:'حفظ الصورة',exact:true}).click();
  assert.equal((await imageResponse).status(),200);
  await op.getByText('تم حفظ الصورة.',{exact:true}).waitFor();
  await op.getByRole('dialog').getByRole('button',{name:'إغلاق',exact:true}).last().click();
  assert.equal(await m.getByRole('button',{name:'إضافة منتج',exact:true}).count(),0);
  await op.getByRole('button',{name:'مراجعة هويات المتاجر السابقة',exact:true}).click();
  const legacy=op.getByRole('row').filter({hasText:'حليب قديم'});
  await legacy.getByRole('button',{name:'مراجعة الربط',exact:true}).click();
  const dialog=op.getByRole('dialog');
  await dialog.locator('input').fill('حليب محدث');
  await dialog.getByRole('button',{name:/^بحث$/}).click();
  await dialog.getByRole('button',{name:/حليب محدث.*نصف لتر/}).click();
  try{await dialog.getByRole('button',{name:'تأكيد الربط',exact:true}).click({timeout:8000})}
  catch(e){console.error('Legacy dialog',await op.getByRole('dialog').allTextContents());throw e}
  await legacy.waitFor({state:'hidden'});
  const migrated=(await request(m,'/stores/'+storeId+'/items')).find(x=>x.id===legacyId);
  assert.equal(migrated.title,'حليب محدث · نصف لتر');assert.equal(migrated.priceMinor,240);assert.equal(migrated.stockQty,4);
  await op.getByRole('button',{name:'استيراد هويات CSV',exact:true}).click();
  const importer=op.getByRole('dialog');
  await importer.locator('textarea').fill('title,brand,label,gtin\nعصير اختبار,علامة اختبار,عبوة,');
  await importer.getByRole('button',{name:'معاينة الصفوف',exact:true}).click();
  await importer.getByRole('button',{name:'إضافة الهويات الجديدة',exact:true}).click();
  await importer.getByText('أُضيف',{exact:true}).waitFor();
  await importer.getByRole('button',{name:'إغلاق',exact:true}).last().click();
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
  await m.getByRole('button',{name:'اقتراح منتج ومتابعة الاقتراحات',exact:true}).click();
  await m.getByLabel('اسم المنتج المقترح').fill('خبز خاص بالمتجر');
  await m.getByLabel('العلامة التجارية المقترحة').fill('مخبز الاختبار');
  await m.getByLabel('المتغير أو الحجم المقترح').fill('حبة');
  let proposalRequest;
  await m.route('**/catalogue-proposals',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   proposalRequest=route.request().postDataJSON().requestId;
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await m.getByRole('button',{name:'إرسال الاقتراح',exact:true}).click();
  await m.getByText('لم تتأكد النتيجة. أعد تأكيد الاقتراح نفسه.').waitFor();
  await m.reload();
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
  await m.getByRole('button',{name:'اقتراح منتج ومتابعة الاقتراحات',exact:true}).click();
  let retryProposal;
  await m.route('**/catalogue-proposals',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   retryProposal=route.request().postDataJSON().requestId;await route.continue();
  },{times:1});
  await m.getByRole('button',{name:'إعادة تأكيد الاقتراح',exact:true}).click();
  await m.getByText('أُرسل الاقتراح للمراجعة.').waitFor();
  assert.equal(retryProposal,proposalRequest);
  await op.reload();await openOperatorSection(op,'كتالوج المنتجات');
  let proposalRow=op.getByRole('row').filter({hasText:'خبز خاص بالمتجر'});
  await proposalRow.getByRole('button',{name:'مراجعة',exact:true}).click();
  await op.getByRole('button',{name:'اعتماد وإنشاء',exact:true}).click();
  await proposalRow.waitFor({state:'hidden'});
  await op.getByRole('button',{name:'جميع الاقتراحات',exact:true}).click();
  await proposalRow.getByRole('button',{name:'الصورة',exact:true}).click();
  await op.getByRole('dialog').locator('input[type=file]').setInputFiles({name:'sample.png',mimeType:'image/png',
   buffer:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEUlEQVR4nGP4z8AARGDiPwMAHfAD/aAzCYkAAAAASUVORK5CYII=','base64')});
  await op.getByRole('button',{name:'حفظ الصورة',exact:true}).click();
  await op.getByText('تم حفظ الصورة.',{exact:true}).waitFor();
  await op.getByRole('dialog').getByRole('button',{name:'إغلاق',exact:true}).last().click();
  await op.getByRole('button',{name:'قيد المراجعة',exact:true}).click();
  await m.getByRole('button',{name:'تحديث الاقتراحات',exact:true}).click();
  await m.getByRole('button',{name:'استخدام المنتج المعتمد',exact:true}).click();
  await m.getByText('خاص بمتجرك',{exact:true}).first().waitFor();
  await m.getByLabel('السعر بالوحدة الصغرى للعملة').fill('90');
  await m.getByLabel('المخزون الأولي').fill('4');
  const added=m.waitForResponse(r=>r.url().endsWith('/shared-catalogue-offers')&&r.request().method()==='POST');
  await m.getByRole('button',{name:'إضافة إلى المتجر',exact:true}).click();
  assert.equal((await added).status(),200);
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
  await m.getByLabel('اسم المنتج أو الباركود').fill('خبز خاص بالمتجر');
  await m.getByRole('button',{name:'بحث في الكتالوج',exact:true}).click();
  await m.getByRole('button',{name:/خاص بمتجرك.*خبز خاص بالمتجر/}).click();
  await m.getByRole('button',{name:'أؤكد حصولي على موافقة أصحاب الحقوق للنشر',exact:true}).click();
  await m.getByRole('button',{name:'طلب نشر المنتج كمشترك',exact:true}).click();
  await m.getByText('أُرسل طلب نشر المنتج للمراجعة.').waitFor();
  await op.reload();await openOperatorSection(op,'كتالوج المنتجات');
  proposalRow=op.getByRole('row').filter({hasText:'خبز خاص بالمتجر'}).filter({hasText:'قيد المراجعة'});
  let releaseImage;
  const imageGate=new Promise(resolve=>{releaseImage=resolve});
  await op.route('**/operator/catalogue/variants/*/image',async route=>{await imageGate;await route.continue()});
  const imageRequested=op.waitForRequest(r=>r.url().includes('/operator/catalogue/variants/')&&r.url().endsWith('/image'));
  await proposalRow.getByRole('button',{name:'مراجعة',exact:true}).click();
  await imageRequested;
  assert.equal(await op.getByRole('button',{name:'اعتماد النشر',exact:true}).isDisabled(),true);
  releaseImage();
  await op.getByText('طلب نشر المنتج الخاص بجميع متغيراته وصوره',{exact:true}).waitFor();
  await op.getByAltText('صورة المتغير المطلوب نشره').waitFor();
  const imageWidth=await op.getByAltText('صورة المتغير المطلوب نشرها').evaluate(async image=>{
   await image.decode();return image.naturalWidth;
  });
  assert.ok(imageWidth>0);
  await op.getByRole('button',{name:'اعتماد النشر',exact:true}).click({trial:true});
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)await op.screenshot({
   path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/promotion-review.png',animations:'disabled'
  });
  await op.getByRole('button',{name:'اعتماد النشر',exact:true}).click();
  await proposalRow.waitFor({state:'hidden'});
  await m.getByRole('button',{name:'تحديث الاقتراحات',exact:true}).click();
  const published=await request(m,'/stores/'+storeId+'/shared-catalogue?q='+encodeURIComponent('خبز خاص بالمتجر')+'&after=0');
  assert.equal(published.length,1);assert.equal(published[0].scopeStoreId,null);
  console.log('Shared catalogue browser journey passed');
 }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1});
