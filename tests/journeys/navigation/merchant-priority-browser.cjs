// Merchant attention uses the full authorized Store and opens the existing order.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');

async function run(){
 const [origin,email,password,storeName,storeId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  await serveFixtureRole(page,origin,'merchant');
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const attentionPath='/stores/'+storeId+'/orders/attention';
  const matches=url=>url.pathname===attentionPath;
  const first=page.waitForResponse(r=>matches(new URL(r.url()))&&r.status()===200);
  await openMerchantSection(page,'الطلبات',storeName);
  const response=await first;
  const attention=await response.json();
  assert.equal(attention.storeId,storeId);
  assert.equal(attention.more,true);
  const item=attention.items.find(row=>row.reason==='accept'&&row.orderId>=9200&&row.orderId<9225);
  assert.ok(item,'An older pending order must appear in Store attention');
  const panel=page.getByTestId('merchant-order-attention');
  const open=panel.getByRole('button',{name:new RegExp('طلب #'+item.orderId+' ·')});
  await open.waitFor();
  const pageRead=await page.request.get(origin+'/stores/'+storeId+'/orders/page?state=all');
  assert.equal(pageRead.status(),200);
  const currentPage=await pageRead.json();
  assert.ok(!currentPage.items.some(order=>order.id===item.orderId),'Suggested order must be outside the current page');
  let writes=0;
  page.on('request',request=>{if(!['GET','HEAD','OPTIONS'].includes(request.method()))writes++});
  const exact=page.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+storeId+'/orders/'+item.orderId);
  await open.click();
  assert.equal((await exact).status(),200);
  await page.getByText('نتيجة البحث عن الطلب رقم '+item.orderId,{exact:true}).waitFor();
  await page.getByRole('button',{name:'العودة إلى قائمة الطلبات',exact:true}).click();
  await panel.waitFor();
  const refresh=panel.getByRole('button',{name:'تحديث أولويات الطلبات',exact:true});
  for(const [status,message] of [[503,'تعذّرت قراءة أولويات المتجر. أعد المحاولة.'],[404,'لا يمكنك قراءة أولويات هذا المتجر. تحقق من صلاحية الوصول.']]){
   const fail=route=>route.fulfill({status,json:{code:'unavailable'}});
   await page.route(matches,fail);
   await refresh.click();
   await panel.getByText(message,{exact:true}).waitFor();
   assert.equal(await panel.getByRole('button',{name:new RegExp('طلب #'+item.orderId+' ·')}).count(),0);
   await page.unroute(matches,fail);
   const recovered=page.waitForResponse(r=>matches(new URL(r.url()))&&r.status()===200);
   await refresh.click();
   await recovered;
   await panel.getByRole('button',{name:new RegExp('طلب #'+item.orderId+' ·')}).waitFor();
  }
  assert.equal(writes,0,'Reading and navigating must not write orders');
  console.log('Merchant Store order attention, exact lookup, denial and recovery passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
