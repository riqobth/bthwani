const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
async function verify(){
 const [origin,email,password,storeName,itemId,orderId,branchName]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  await serveFixtureRole(page,origin,'merchant');await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await openMerchantSection(page,'المنتجات والمخزون',storeName);
  const row=page.getByTestId('catalog-offer-'+itemId);
  await row.getByRole('button',{name:'عرض المخزون — خبز بر',exact:true}).click();
  await row.getByRole('button',{name:'عرض أوامر الشراء',exact:true}).click();
  const panel=row.getByTestId('purchase-receipts-'+orderId);
  const path=u=>u.pathname.endsWith('/purchase-orders/'+orderId+'/received-deliveries');
  await page.route(path,route=>route.abort());
  await panel.getByRole('button',{name:'سجل الاستلامات',exact:true}).click();
  await panel.getByText('تعذّر عرض سجل الاستلامات. أعد المحاولة.',{exact:true}).waitFor();
  await page.unroute(path);
  const response=page.waitForResponse(r=>path(new URL(r.url())));
  await panel.getByRole('button',{name:'سجل الاستلامات',exact:true}).click();
  const result=await response;
  assert.equal(result.status(),200);assert.equal((await result.json()).length,3);
  await panel.getByText(/central-history.*الرصيد المركزي/).waitFor();
  await panel.getByText(new RegExp('branch-history.*'+branchName)).waitFor();
  await panel.getByText('الدفعة: LOT-HISTORY · 2090-12-31',{exact:true}).waitFor();
  await panel.getByRole('button',{name:'تحديث سجل الاستلامات',exact:true}).click();
  await panel.getByText(/central-history.*الرصيد المركزي/).waitFor();
  const order=panel.locator('..');
  await order.getByRole('button',{name:'استلام من هذا الأمر',exact:true}).click();
  const purchases=row.getByTestId('purchase-orders');
  await purchases.getByLabel('الكمية').fill('١');
  await purchases.getByLabel('مرجع التسليم').fill('after-history');
  await purchases.getByRole('button',{name:'مراجعة الاستلام',exact:true}).click();
  await purchases.getByRole('button',{name:'تأكيد',exact:true}).click();
  await purchases.getByText('سُجّل استلام أمر الشراء.',{exact:true}).waitFor();
  await panel.getByRole('button',{name:'سجل الاستلامات',exact:true}).click();
  await panel.getByText(/after-history.*الرصيد المركزي/).waitFor();
  await panel.getByText(/central-history.*الرصيد المركزي/).waitFor();
  console.log('PASS Merchant purchase history, failed read retry and refresh after receipt');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error('Purchase receipt history browser:',e.message);process.exitCode=1});
