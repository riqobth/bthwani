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
  await page.goto(origin+'/?account=1');
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
  await coverage.checkpoint(page);
  await page.goto(origin+'/store/'+storeId);
  await page.getByLabel('البحث في منتجات المتجر',{exact:true}).fill('حليب الخيارات التجريبي');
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
  const details=page.getByTestId('store-offer-details');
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
  console.log('PASS Customer linked options, retry, quantity changes and cart identity');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
}
run().catch(error=>{console.error(error);process.exitCode=1});
