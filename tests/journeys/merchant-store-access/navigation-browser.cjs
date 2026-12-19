// Synthetic local Merchant workspace. Credentials are supplied on stdin.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [url,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/merchant\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  for(const width of [430,1200]){
   const page=await browser.newPage({viewport:{width,height:850}});
   await page.goto(url);
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   const button=name=>page.getByRole('button',{name,exact:true});
   await button('نظرة عامة').waitFor();
   const performance=page.getByTestId('merchant-store-performance');
   await performance.getByText(/إجمالي الطلبات/).waitFor();
   assert.equal(await performance.getByRole('button',{name:'آخر 7 يومًا',exact:true}).getAttribute('aria-pressed'),'true');
   assert.equal(await performance.getByRole('button',{name:'آخر 30 يومًا',exact:true}).getAttribute('aria-pressed'),'false');
   const first=await performance.getByTestId('performance-status-pending').boundingBox();
   const second=await performance.getByTestId('performance-status-accepted').boundingBox();
   const third=await performance.getByTestId('performance-status-ready').boundingBox();
   assert.ok(first&&second&&third);
   assert.ok(Math.abs(second.y-first.y)<5&&third.y>first.y);
   if(width===430){
    await button('المزيد').click();
    await button('إعدادات المتجر').click();
    const settings=page.getByTestId('store-settings-navigation');
    const details=await settings.getByRole('button',{name:'بيانات المتجر'}).boundingBox();
    const operations=await settings.getByRole('button',{name:'استقبال الطلبات'}).boundingBox();
    const hours=await settings.getByRole('button',{name:'ساعات العمل'}).boundingBox();
    assert.ok(details&&operations&&hours);
    assert.ok(Math.abs(details.y-operations.y)<5&&hours.y>details.y);
    assert.equal(await button('المزيد').getAttribute('aria-pressed'),'true');
    assert.equal(await button('إعدادات المتجر').count(),0);
    await button('المزيد').focus();
    await page.keyboard.press('Enter');
    await button('إعدادات المتجر').waitFor();
    assert.equal(await button('إعدادات المتجر').getAttribute('aria-pressed'),'true');
    assert.equal(await button('المزيد').getAttribute('aria-expanded'),'true');
    if(process.env.BTHWANI_NAV_SCREENSHOT)await page.screenshot({path:process.env.BTHWANI_NAV_SCREENSHOT});
   }else{
    await button('إعدادات المتجر').click();
    assert.equal(await button('إعدادات المتجر').getAttribute('aria-pressed'),'true');
   }
   await page.emulateMedia({colorScheme:'dark'});
   await button('الطلبات').click();
   if(width===430)assert.equal(await button('المزيد').getAttribute('aria-pressed'),'false');
   await page.close();
  }
  console.log('Merchant navigation passed at narrow and wide widths');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
