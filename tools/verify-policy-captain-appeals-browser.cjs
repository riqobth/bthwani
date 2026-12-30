// Verify direct Support navigation and scoped denial in the local synthetic profile.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {page,origin}=await login(browser,'operator');
  await page.goto(origin+'/#/policies');
  await page.getByRole('link',{name:'فتح مراجعة اعتراضات الكباتن'}).click({timeout:60000});
  assert.equal(new URL(page.url().split('#')[1],origin).searchParams.get('view'),'captain-appeals');
  const section=page.getByRole('region',{name:'اعتراضات الكباتن'});
  await section.getByRole('button',{name:'تحديث الاعتراضات'}).waitFor({timeout:60000});
  await audit(page,section);
  await page.route('**/operator/support/captain-appeals*',route=>route.fulfill({
   status:403,contentType:'application/json',body:'{}'
  }));
  await section.getByRole('button',{name:'تحديث الاعتراضات'}).click();
  await section.getByText('لا تتوفر صلاحية عرض اعتراضات الكباتن.').waitFor();
  await page.unroute('**/operator/support/captain-appeals*');
  await section.getByRole('button',{name:'تحديث الاعتراضات'}).click();
  await section.getByText('لا تتوفر صلاحية عرض اعتراضات الكباتن.').waitFor({state:'hidden'});
  await page.reload();await section.getByRole('button',{name:'تحديث الاعتراضات'}).waitFor({timeout:60000});
  console.log('PASS direct Captain appeals navigation, scoped denial, recovery, reload, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
