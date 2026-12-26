const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');

async function run(){
 const [origin,storeId,anchor,sibling,[email,password]]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(),coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await serveFixtureRole(page,origin,'customer');
  await coverage.start(page,'customer',origin);
  await page.goto(origin+'/store/'+storeId);
  const guestFavorite=page.getByRole('button',{name:'حفظ في المفضلة',exact:true});
  await guestFavorite.waitFor();
  await guestFavorite.click();
  await page.waitForURL(url=>url.searchParams.get('account')==='1');
  await page.getByLabel('البريد الإلكتروني',{exact:true}).waitFor();
  await page.goBack();
  await guestFavorite.waitFor();
  console.log('PASS Guest Store favorite opens sign-in and preserves browser return');
  await page.goto(origin+'/?account=1');
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
  await coverage.checkpoint(page);
  await page.goto(origin+'/store/'+storeId);
  await page.getByRole('button',{name:'البحث في المنتجات',exact:true}).waitFor();
  await page.getByRole('button',{name:'كل المنتجات',exact:true}).waitFor();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)
   await page.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/customer-store-overview.png'});
  await page.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
  await page.getByText('السلة فارغة. أضف منتجًا لمراجعة فاتورتك.',{exact:true}).waitFor();
  await page.getByRole('button',{name:'إغلاق الفاتورة',exact:true}).click();
  await page.context().grantPermissions(['clipboard-read','clipboard-write']);
  await page.getByRole('button',{name:'مشاركة المتجر',exact:true}).click();
  await page.getByText('تم نسخ الرابط',{exact:true}).waitFor();
  await page.getByRole('button',{name:'حسابي',exact:true}).click();
  await page.waitForURL(url=>url.searchParams.get('account')==='1');
  await page.goBack();
  await page.getByRole('button',{name:'البحث في المنتجات',exact:true}).waitFor();
  let searchFail=true;
  await page.route(url=>url.pathname===`/public/stores/${storeId}/items`&&
   url.searchParams.get('q')==='حليب الخيارات التجريبي',async route=>{
    if(searchFail){searchFail=false;await route.fulfill({status:503,contentType:'application/json',body:'{}'});}
    else await route.continue();
   });
  const openSearch=page.getByRole('button',{name:'البحث في المنتجات',exact:true});
  await openSearch.click();
  const searchDialog=page.getByTestId('store-product-search');
  const searchField=searchDialog.getByLabel('عبارة بحث منتجات المتجر',{exact:true});
  await searchField.waitFor();
  await page.waitForFunction(()=>document.activeElement?.getAttribute('aria-label')==='عبارة بحث منتجات المتجر');
  await searchField.fill('صنف الصفحة');
  const pageResults=searchDialog.getByRole('button',{name:/^عرض صنف الصفحة/});
  await pageResults.first().waitFor();
  assert.equal(await pageResults.count(),24);
  await searchDialog.getByRole('button',{name:'عرض المزيد من النتائج',exact:true}).click();
  assert.equal(await pageResults.count(),48);
  await searchDialog.getByRole('button',{name:'عرض المزيد من النتائج',exact:true}).click();
  assert.equal(await pageResults.count(),49);
  await searchField.fill('حليب الخيارات التجريبي');
  await searchDialog.getByText('تعذر البحث حاليًا.',{exact:true}).waitFor();
  await searchDialog.getByRole('button',{name:'إعادة البحث',exact:true}).click();
  await searchDialog.getByRole('button',{name:/^عرض حليب الخيارات التجريبي/}).first().waitFor();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)
   await page.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/customer-store-search.png'});
  await searchDialog.getByRole('button',{name:/^عرض حليب الخيارات التجريبي/}).first().click();
  const details=page.getByTestId('store-offer-details');
  await details.getByText('الخيارات المتاحة',{exact:true}).waitFor();
  await details.getByRole('button',{name:'العودة إلى البحث',exact:true}).click();
  await details.waitFor({state:'hidden'});
  await searchField.waitFor();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS){
   await page.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/customer-search-return.png'});
  }
  assert.equal(await searchField.inputValue(),'حليب الخيارات التجريبي');
  await searchDialog.getByRole('button',{name:'مسح عبارة البحث',exact:true}).click();
  await searchDialog.getByText('اكتب اسم المنتج أو وحدته أو رقمه أو الباركود.',{exact:true}).waitFor();
  await page.keyboard.press('Escape');
  await searchDialog.waitFor({state:'hidden'});
  console.log('PASS Customer header search focus, retry, selection, clearing and keyboard dismissal');
  await require('../_shared/store-search.cjs').searchStore(page,'حليب الخيارات التجريبي');
  const card=page.getByTestId('market-offer-'+anchor);
  await card.waitFor();
  let fail=true,requests=0;
  await page.route(url=>url.pathname===`/public/stores/${storeId}/items`&&
    url.searchParams.get('relatedTo')===String(anchor),async route=>{
   requests++;
   if(fail){fail=false;await route.fulfill({status:503,contentType:'application/json',body:'{}'});}
   else await route.continue();
  });
  await card.getByRole('button',{name:/^عرض خيارات /}).click();
  await details.getByText('تعذر تحميل خيارات المنتج.',{exact:true}).waitFor();
  await details.getByRole('button',{name:'إعادة تحميل الخيارات',exact:true}).click();
  await details.getByText('الخيارات المتاحة',{exact:true}).waitFor();
  const first=details.getByTestId('store-product-option-'+anchor);
  const second=details.getByTestId('store-product-option-'+sibling);
  await details.getByText('حليب الخيارات التجريبي',{exact:true}).waitFor();
  await first.getByText('لتر',{exact:true}).waitFor();
  await second.getByText('نصف لتر',{exact:true}).waitFor();
  await first.getByText('3.00 YER',{exact:false}).waitFor();
  await second.getByText('1.80 YER',{exact:false}).waitFor();
  await second.getByRole('button',{name:'إضافة للسلة',exact:true}).click();
  await second.getByText('1',{exact:true}).waitFor();
  await second.getByRole('button',{name:/^إضافة .* من التفاصيل$/}).click();
  await second.getByText('2',{exact:true}).waitFor();
  await second.getByRole('button',{name:/^إنقاص .* من التفاصيل$/}).click();
  await second.getByText('1',{exact:true}).waitFor();
  await second.getByRole('button',{name:'إزالة من السلة',exact:true}).click();
  await second.getByRole('button',{name:'إضافة للسلة',exact:true}).click();
  await second.getByText('1',{exact:true}).waitFor();
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)
   await page.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/customer-options.png'});
  await coverage.checkpoint(page);
  await details.getByRole('button',{name:'إغلاق الخيارات',exact:true}).click();
  const siblingCard=page.getByTestId('market-offer-'+sibling);
  await siblingCard.getByLabel(/^كمية /).waitFor();
  assert.equal(await siblingCard.getByLabel(/^كمية /).inputValue(),'1');
  assert.equal(requests,2);
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS){
   await siblingCard.scrollIntoViewIfNeeded();
   await page.screenshot({path:process.env.BTHWANI_CATALOGUE_SCREENSHOTS+'/customer-store-products.png'});
  }
  await page.setViewportSize({width:1280,height:850});
  await openSearch.click();
  await searchField.waitFor();
  await searchDialog.getByRole('button',{name:'إغلاق البحث',exact:true}).click();
  await searchDialog.waitFor({state:'hidden'});
  await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
  await page.waitForURL(url=>url.pathname==='/');
  console.log('PASS Customer Store header account, share, invoice and return navigation');
  console.log('PASS Customer Store search opens and closes on wide screens');
  console.log('PASS Customer linked options, retry, quantity changes and cart identity');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
}
run().catch(error=>{console.error(error);process.exitCode=1});
