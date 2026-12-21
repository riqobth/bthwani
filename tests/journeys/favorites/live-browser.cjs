const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const fs=require('fs');
const assert=require('assert/strict');

async function verify(){
 const fixture=process.argv[2]==='--fixture'?JSON.parse(fs.readFileSync(0,'utf8')):null;
 const root=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
 const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!fixture&&(!root||!/^\d+$/.test(port)))throw new Error('Synthetic preview configuration required');
 const coverage=new BrowserCoverage();
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  const origin=fixture?.[0]||'http://customer.localhost:'+port;
  const [email,password]=fixture?fixture[1]:fs.readFileSync(root+'/customer.txt','utf8').trim().split('\n');
  if(fixture){
   await serveFixtureRole(page,origin,'customer');
   await coverage.start(page,'customer',origin);
  }
  await page.goto(origin+'/?account=1');
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
  const request=page.context().request;
  const stores=await (await request.get(origin+'/public/stores')).json();
  let store;
  for(const candidate of stores){
   const r=await request.get(origin+'/me/favorite-stores/'+candidate.id);
   if(r.ok()&&!(await r.json()).saved){store=candidate;break;}
  }
  assert.ok(store,'A synthetic Store not already saved is required');
  await coverage.checkpoint(page);await page.goto(origin+'/store/'+store.id);
  await page.getByText('حفظ في المفضلة',{exact:true}).waitFor();
  let calls=0;
  await page.route('**/me/favorite-stores/'+store.id,async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   calls++;
   assert.equal((await route.fetch()).status(),200);
   return route.abort();
  });
  await page.getByText('حفظ في المفضلة',{exact:true}).click();
  await page.getByText('تحديث المفضلة',{exact:true}).click();
  await page.getByText('إزالة من المفضلة',{exact:true}).waitFor();
  await page.getByText('كل المتاجر',{exact:true}).click();
  await page.getByRole('button',{name:'المفضلة',exact:true}).click();
  await page.getByRole('button',{name:store.name,exact:true}).click();
  await page.getByText('إزالة من المفضلة',{exact:true}).click();
  await page.getByText('حفظ في المفضلة',{exact:true}).waitFor();
  assert.equal(calls,1);
  const final=await request.get(origin+'/me/favorite-stores/'+store.id);
  assert.equal((await final.json()).saved,false);
  console.log('PASS authenticated favorite save recovery, navigation and removal');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error(e.message.replace(/[^\n]*password[^\n]*/gi,'[redacted]'));process.exitCode=1});
