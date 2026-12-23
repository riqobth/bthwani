const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [origin,email,password,storeName,storeId,itemId,branchName]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  await serveFixtureRole(page,origin,'merchant');
  await coverage.start(page,'merchant',origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const inspect=async()=>{
   await openMerchantSection(page,'المنتجات والمخزون',storeName);
   const row=page.getByTestId('catalog-offer-'+itemId);
   await row.getByRole('button',{name:'عرض المخزون — خبز بر',exact:true}).click();
   await row.getByRole('button',{name:'عرض أرصدة المواقع',exact:true}).click();
   await row.getByRole('button',{name:new RegExp('^'+branchName+' · (4|2) رغيف$')}).click();
   return row.locator('[data-testid^="stock-count-a071"]');
  };
  let row=await inspect();
  await row.getByLabel('العدد الفعلي').fill('٢');
  const path='/stores/'+storeId+'/items/'+itemId+'/stock/count';
  const matchPath=u=>u.pathname===path;
  let input,receipt;
  await page.route(matchPath,async route=>{
   input=route.request().postDataJSON();
   const response=await route.fetch();
   assert.equal(response.status(),200);
   receipt=await response.json();
   await route.abort();
  });
  await row.getByLabel('سبب الجرد أو الفرق').fill('فرق العد الفعلي');
  await row.getByRole('button',{name:'مراجعة الجرد',exact:true}).click();
  await row.getByRole('button',{name:'تأكيد الجرد',exact:true}).click();
  await row.getByText('النتيجة غير مؤكدة. أعد التحقق من نفس الجرد.',{exact:true}).waitFor();
  assert.equal(receipt.physicalQty,2);
  assert.equal(receipt.branchId,input.branchId);
  await page.unroute(matchPath);
  let posts=0;
  page.on('request',r=>{if(r.method()==='POST'&&matchPath(new URL(r.url())))posts++});
  await coverage.checkpoint(page);await page.reload();
  row=await inspect();
  // The refreshed balance is already the committed quantity.
  const retry=row.getByRole('button',{name:'إعادة التحقق من الجرد',exact:true});
  await retry.waitFor();
  assert.equal(posts,0);
  const response=page.waitForResponse(r=>matchPath(new URL(r.url()))&&r.request().method()==='POST');
  await retry.click();
  const result=await response;
  assert.deepEqual(result.request().postDataJSON(),input);
  assert.deepEqual(await result.json(),receipt);
  await row.getByText(/السبب فرق العد الفعلي · اعتمد مالك المتجر/).waitFor();
  const history=page.getByTestId('count-approvals-'+receipt.stockId);
  await history.getByRole('button',{name:'عرض سجل اعتمادات الجرد',exact:true}).click();
  await history.getByText(/السبب: فرق العد الفعلي/).first().waitFor();
  await history.getByText(/اعتمد مالك المتجر/).first().waitFor();
  assert.equal(posts,1);
  await page.getByRole('button',{name:branchName+' · 2 رغيف',exact:true}).waitFor();
  console.log('Merchant branch count lost-response recovery passed');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error('Branch count browser:',e.message);process.exitCode=1});
