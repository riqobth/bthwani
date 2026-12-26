const assert=require('node:assert/strict');
const {readFileSync,mkdirSync}=require('node:fs');
const {join}=require('node:path');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

async function verify(){
 const [origins,merchant,operator,storeName]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const artifacts=process.env.BTHWANI_BROWSER_ARTIFACTS;
 if(artifacts)mkdirSync(artifacts,{recursive:true});
 async function capture(page,name){
  if(artifacts){
   await page.waitForTimeout(500);
   await page.screenshot({path:join(artifacts,name+'.png')});
  }
 }
 const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGP4z8AARCDwn+E/iAMAL+IF+0BO6YQAAAAASUVORK5CYII=','base64');
 let phase='startup',op,icon;
 async function uploadIcon(page){
  await page.getByRole('button',{name:'رفع أيقونة جديدة',exact:true}).click();
  const dialog=page.getByRole('dialog',{name:'رفع أيقونة مخصصة',exact:true});
  await dialog.locator('input[type=file]').setInputFiles({name:'test-icon.png',mimeType:'image/png',buffer:png});
  await dialog.getByAltText('معاينة الأيقونة').waitFor();
  await dialog.getByLabel('اسم الأيقونة في المكتبة').fill('أيقونة اختبار مشتركة');
  await dialog.getByLabel('مرجع حق الاستخدام').fill('مرجع اختبار داخلي');
  await dialog.getByRole('checkbox').check();
  await dialog.locator('input[type=file]').setInputFiles({name:'invalid.txt',mimeType:'text/plain',buffer:Buffer.from('invalid')});
  await dialog.getByText('اختر ملف PNG لا يتجاوز 512 كيلوبايت.').waitFor();
  assert.equal(await dialog.getByRole('checkbox').isChecked(),false);
  assert.equal(await dialog.getByRole('button',{name:'رفع واختيار',exact:true}).isDisabled(),true);
  await dialog.locator('input[type=file]').setInputFiles({name:'test-icon.png',mimeType:'image/png',buffer:png});
  await dialog.getByAltText('معاينة الأيقونة').waitFor();
  await dialog.getByRole('checkbox').check();
  const response=page.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/operator/category-icons')&&r.request().method()==='POST');
  await dialog.getByRole('button',{name:'رفع واختيار',exact:true}).click();
  const result=await response;assert.equal(result.status(),200);
  const asset=await result.json();assert.match(asset.digest,/^[0-9a-f]{64}$/);
  await dialog.waitFor({state:'hidden'});return asset;
 }
 async function pageFor(role,account){
  const page=await browser.newPage({viewport:{width:1280,height:900}});
  await serveFixtureRole(page,origins[role],role,{gateway:true});
  await page.goto(origins[role]);
  if(account){
   await page.getByLabel('البريد الإلكتروني').fill(account[0]);
   await page.getByLabel('كلمة المرور').fill(account[1]);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
  }
  return page;
 }
 try{
  const customer=await pageFor('customer');
  await customer.getByRole('button',{name:'كل التصنيفات',exact:true}).click();
  await capture(customer,'customer-categories');
  await customer.getByRole('button',{name:'إغلاق التصنيفات',exact:true}).click();
  phase='Operator category management';
  op=await pageFor('operator',operator);
  await openOperatorSection(op,'تصنيفات الصفحة الرئيسية');
  await op.getByRole('button',{name:'إضافة تصنيف',exact:true}).waitFor();
  await capture(op,'operator-categories');
  await op.getByRole('button',{name:'إضافة تصنيف',exact:true}).click();
  await op.getByLabel('اسم التصنيف',{exact:true}).fill('مطاعم اختبار المنصة');
  await op.locator('.ant-modal:visible').last().getByText('مطاعم',{exact:true}).waitFor();
  await capture(op,'operator-category-editor');
  icon=await uploadIcon(op);
  const unpublished=await customer.request.get(origins.customer+'/category-icons/'+icon.digest+'/image');
  assert.equal(unpublished.status(),404);
  await op.getByLabel('ترتيب الظهور',{exact:true}).fill('9999');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByText('تم حفظ التصنيف.',{exact:true}).waitFor();
  const categoryRow=op.getByRole('row').filter({hasText:'مطاعم اختبار المنصة'});
  await categoryRow.getByRole('button',{name:'تقديم مطاعم اختبار المنصة'}).click();
  await op.getByText('تم حفظ ترتيب التصنيفات.',{exact:true}).waitFor();
  await categoryRow.getByRole('button',{name:'ظاهر',exact:true}).click();
  await op.getByRole('button',{name:'تأكيد',exact:true}).click();
  await categoryRow.getByRole('button',{name:'مخفي',exact:true}).click();
  await op.getByRole('button',{name:'تأكيد',exact:true}).click();
  await categoryRow.getByRole('button',{name:'ظاهر',exact:true}).waitFor();
  phase='Operator store assignment';
  await op.getByRole('tab',{name:'ربط المتاجر'}).click();
  const storeRow=op.getByRole('row').filter({hasText:storeName});
  await storeRow.getByRole('button',{name:'تغيير',exact:true}).click();
  const assignment=op.getByRole('dialog',{name:'تصنيف '+storeName,exact:true}).getByRole('combobox');
  await assignment.click();
  await assignment.fill('مطاعم اختبار المنصة');
  await op.locator('.ant-select-item-option').filter({hasText:'مطاعم اختبار المنصة'}).click();
  await op.getByRole('button',{name:'حفظ الربط',exact:true}).click();
  await op.getByText('تم ربط المتجر بالتصنيف.',{exact:true}).waitFor();
  await op.getByRole('dialog',{name:'تصنيف '+storeName,exact:true}).waitFor({state:'hidden'});
  await op.getByRole('tab',{name:'التصنيفات',exact:true}).click();
  await categoryRow.getByRole('button',{name:'تعديل',exact:true}).click();
  await op.getByLabel('اسم التصنيف',{exact:true}).fill('مطاعم مخصصة للمنصة');
  await op.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByRole('row').filter({hasText:'مطاعم مخصصة للمنصة'}).waitFor();
  await op.getByRole('dialog',{name:'تعديل التصنيف',exact:true}).waitFor({state:'hidden'});
  await op.getByRole('tab',{name:'ربط المتاجر'}).click();
  await storeRow.getByText('مطاعم مخصصة للمنصة',{exact:true}).waitFor();
  await op.getByRole('tab',{name:'التصنيفات',exact:true}).click();
  await op.getByRole('button',{name:'إضافة تصنيف',exact:true}).click();
  const editor=op.locator('.ant-modal:visible').last();
  await editor.getByLabel('اسم التصنيف',{exact:true}).fill('خدمة اختبار المنصة');
  await editor.getByLabel('وجهة التصنيف',{exact:true}).click();
  await op.locator('.ant-select-item-option').filter({hasText:'وصل لي'}).click();
  await editor.getByRole('button',{name:'حفظ',exact:true}).click();
  await op.getByText('تم حفظ التصنيف.',{exact:true}).waitFor();
  await op.getByRole('dialog',{name:'إضافة تصنيف',exact:true}).waitFor({state:'hidden'});
  await op.locator('.ant-modal-wrap:visible').waitFor({state:'hidden'});
  phase='Merchant category request';
  const m=await pageFor('merchant',merchant);
  await openMerchantSection(m,'المنتجات والمخزون',storeName);
  await m.getByRole('button',{name:'إضافة من الكتالوج',exact:true}).click();
  await m.getByRole('button',{name:'اقتراح منتج ومتابعة الاقتراحات',exact:true}).click();
  await m.getByRole('button',{name:'طلب تصنيف غير موجود',exact:true}).click();
  await m.getByLabel('اسم التصنيف المطلوب').fill('تصنيف اختبار مقترح');
  const submitted=m.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/product-category-requests')&&r.request().method()==='POST');
  await m.getByRole('button',{name:'إرسال طلب التصنيف',exact:true}).click();
  assert.equal((await submitted).status(),200);
  await m.getByText('أُرسل طلب التصنيف للمشغّل.',{exact:true}).waitFor();
  phase='Operator product category review';
  await openOperatorSection(op,'كتالوج المنتجات');
  await op.getByRole('button',{name:'طلبات تصنيفات المنتجات',exact:true}).click();
  const requestRow=op.getByRole('row').filter({hasText:'تصنيف اختبار مقترح'});
  await requestRow.getByRole('button',{name:'مراجعة',exact:true}).click();
  await op.getByRole('button',{name:'تأكيد القرار',exact:true}).click();
  await requestRow.getByText('معتمد',{exact:true}).waitFor();
  await op.getByRole('dialog',{name:'طلبات تصنيفات المنتجات',exact:true}).locator('.ant-modal-close').click();
  phase='Operator reuses uploaded icon for product category';
  await op.getByRole('button',{name:'إدارة تصنيفات المنتجات',exact:true}).click();
  await op.getByRole('button',{name:'إضافة تصنيف',exact:true}).click();
  const productEditor=op.locator('.ant-modal:visible').last();
  await productEditor.getByLabel('الاسم العربي',{exact:true}).fill('منتجات بأيقونة مخصصة');
  const iconSearch=productEditor.locator('.ant-select').last().getByRole('combobox');
  await iconSearch.click();await iconSearch.fill('أيقونة اختبار مشتركة');
  await op.locator('.ant-select-item-option').filter({hasText:'أيقونة اختبار مشتركة'}).click();
  await productEditor.getByRole('button',{name:'حفظ',exact:true}).click();
  const productCategories=op.getByRole('dialog',{name:'تصنيفات المنتجات',exact:true});
  const productRow=productCategories.getByRole('row').filter({hasText:'منتجات بأيقونة مخصصة'});
  await productRow.waitFor();
  await productRow.locator('img').evaluate(img=>img.decode());
  await op.getByRole('dialog',{name:'تصنيفات المنتجات',exact:true}).locator('.ant-modal-close').click();
  phase='Customer discovery';
  await customer.goto(origins.customer+'/');
  await customer.getByRole('button',{name:'كل التصنيفات',exact:true}).click();
  await customer.getByRole('button',{name:'مطاعم مخصصة للمنصة',exact:true}).last().waitFor();
  await customer.waitForFunction(d=>Array.from(document.querySelectorAll('img')).some(i=>i.src.includes(d)&&i.naturalWidth>0),icon.digest);
  await customer.getByRole('button',{name:'مطاعم مخصصة للمنصة',exact:true}).last().click();
  await customer.getByText(storeName,{exact:true}).first().waitFor();
  await customer.goto(origins.customer+'/');
  await customer.getByRole('button',{name:'كل التصنيفات',exact:true}).click();
  await customer.getByRole('button',{name:'خدمة اختبار المنصة',exact:true}).last().click();
  await customer.waitForURL(/parcels=1/);
  await customer.goto(origins.customer+'/');
  await customer.getByText('تصنيفات المنتجات',{exact:true}).waitFor();
  await customer.getByText('تصنيف اختبار مقترح',{exact:true}).waitFor();
  await customer.getByRole('button',{name:'منتجات بأيقونة مخصصة',exact:true}).waitFor();
  await customer.waitForFunction(d=>Array.from(document.querySelectorAll('img')).some(i=>i.src.includes(d)&&i.naturalWidth>0),icon.digest);
  console.log('PASS Operator management and assignment, Merchant request and approval, Customer discovery');
 }catch(e){if(op)console.error('Visible modal text:',await op.locator('.ant-modal:visible').allTextContents());
  throw new Error('Platform categories browser failed during '+phase,{cause:e})}
 finally{await browser.close()}
}
verify().catch(e=>{console.error(e);process.exitCode=1});
