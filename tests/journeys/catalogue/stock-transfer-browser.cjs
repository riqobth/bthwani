const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [url,email,password,storeName,storeId,itemId,branchName]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:400,height:844}});
  const coverage=new BrowserCoverage();
  await coverage.start(page,'merchant',url);
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByText(storeName,{exact:true}).first().click();
  const row=page.getByTestId('catalog-offer-'+itemId);
  await row.getByRole('button',{name:'عرض المخزون — خبز بر',exact:true}).click();
  await row.getByRole('button',{name:'عرض أرصدة المواقع',exact:true}).click();
  await row.getByText('المتاح للشراء الآن: 8 رغيف',{exact:true}).waitFor();
  await row.getByRole('button',{name:branchName+' · 0 رغيف',exact:true}).click();
  await row.getByLabel('كمية نقل المخزون').fill('٣');
  const path='/stores/'+storeId+'/items/'+itemId+'/stock/locations';
  const matchPath=u=>u.pathname===path;
  let committed,attempt;
  await page.route(matchPath,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   attempt=route.request().postDataJSON();
   const response=await route.fetch();
   assert.equal(response.status(),200);
   committed=await response.json();
   await route.abort();
  });
  await row.getByRole('button',{name:'نقل إلى الفرع',exact:true}).click();
  assert.equal(attempt,undefined);
  await row.getByRole('button',{name:'تأكيد نقل المخزون',exact:true}).click();
  await row.getByRole('status').filter({hasText:'النتيجة غير مؤكدة'}).waitFor();
  assert.equal(committed.branchAvailableAfter,3);
  assert.equal(committed.availableAfter,5);
  await page.unroute(matchPath);
  const replay=page.waitForResponse(r=>new URL(r.url()).pathname===path&&r.request().method()==='POST');
  await row.getByRole('button',{name:'إعادة التحقق من النقل',exact:true}).click();
  const response=await replay;
  assert.deepEqual(response.request().postDataJSON(),attempt);
  assert.deepEqual(await response.json(),committed);
  await row.getByText('المتاح للشراء الآن: 5 رغيف',{exact:true}).waitFor();
  await row.getByRole('button',{name:branchName+' · 3 رغيف',exact:true}).waitFor();
  await row.getByText('صادر في نقل · 8 ← 5 رغيف',{exact:true}).waitFor();
  await coverage.finish(page);
  console.log('PASS Merchant confirms branch transfer and replays the exact receipt after a lost response');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error('Stock transfer browser:',e.stack.split('\n').filter(l=>l.includes('stock-transfer-browser.cjs:')).join('\n'));process.exitCode=1});
