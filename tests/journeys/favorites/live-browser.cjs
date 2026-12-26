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
  const browse=page.getByRole('button',{name:'المتاجر',exact:true});
  const card=page.getByTestId('market-store-'+store.id);
  const saveFromCard=card.getByRole('button',{name:'حفظ '+store.name+' في المفضلة',exact:true});
  const removeFromCard=card.getByRole('button',{name:'إزالة '+store.name+' من المفضلة',exact:true});
  let pageReads=0,individualReads=0;
  const countReads=req=>{
   if(req.method()!=='GET')return;
   const url=new URL(req.url());
   if(url.pathname==='/me/favorite-stores'&&url.searchParams.has('storeIds'))pageReads++;
   if(/^\/me\/favorite-stores\/\d+$/.test(url.pathname))individualReads++;
  };
  page.on('request',countReads);
  await browse.click();
  await saveFromCard.waitFor({timeout:8000});
  assert.equal(pageReads,1);
  assert.equal(individualReads,0);
  assert.ok((await saveFromCard.boundingBox()).height>=44);
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
  if(process.env.BTHWANI_FAVORITES_SCREENSHOT)await card.screenshot({path:process.env.BTHWANI_FAVORITES_SCREENSHOT});
  let cardSaves=0;
  await page.route('**/me/favorite-stores/'+store.id,async route=>{
   assert.equal(route.request().method(),'PUT');
   cardSaves++;
   assert.equal((await route.fetch()).status(),200);
   await route.abort();
  },{times:1});
  await saveFromCard.focus();
  await page.keyboard.press('Enter');
  await page.getByRole('button',{name:'إعادة تحميل المفضلة',exact:true}).click();
  await removeFromCard.click();
  await saveFromCard.waitFor();
  assert.equal(cardSaves,1);
  assert.equal(new URL(page.url()).searchParams.get('browse'),'1');
  assert.equal((await (await request.get(origin+'/me/favorite-stores/'+store.id)).json()).saved,false);
  page.off('request',countReads);
  // Filtering uses the complete private list and recovers from a failed read.
  await saveFromCard.click();
  await removeFromCard.waitFor();
  const favoriteFilter=page.getByRole('button',{name:'تصفية المتاجر المفضلة',exact:true});
  await page.route('**/me/favorite-stores',route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
  await favoriteFilter.click();
  await page.getByText('تعذر تحميل المتاجر المفضلة.',{exact:true}).waitFor();
  let favoritePages=0;
  const paginatedFavorites=/\/me\/favorite-stores(?:\?|$)/;
  const pageFavorites=async route=>{
   const query=new URL(route.request().url()).searchParams;
   if(query.has('storeIds'))return route.continue();
   favoritePages++;
   if(query.has('before'))return route.continue();
   const items=Array.from({length:50},(_,i)=>({storeId:Number.MAX_SAFE_INTEGER-i,name:'متجر اختباري'}));
   return route.fulfill({json:{items,more:true}});
  };
  await page.route(paginatedFavorites,pageFavorites);
  await page.getByRole('button',{name:'إعادة تحميل قائمة المفضلة',exact:true}).click();
  await card.waitFor();
  assert.equal(favoritePages,2);
  await page.unroute(paginatedFavorites,pageFavorites);
  assert.equal(await favoriteFilter.getAttribute('aria-pressed'),'true');
  const search=page.getByLabel('البحث في المتاجر');
  await search.fill('لا يوجد متجر تجريبي بهذا الاسم');
  await page.getByText('لا توجد متاجر مطابقة للبحث أو التصفية الحالية.',{exact:true}).waitFor();
  await search.fill('');
  await card.waitFor();
  const other=fixture?.[2];
  if(other){
   const account=()=>page.getByRole('button',{name:'حسابي',exact:true}).first().click();
   const signIn=async credentials=>{
    await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
    await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
    await page.getByText('دخول',{exact:true}).click();
    await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
   };
   await account();
   await page.getByText('تسجيل الخروج',{exact:true}).click();
   await signIn(other);
   await browse.click();
   await page.getByRole('button',{name:'كل المتاجر',exact:true}).waitFor();
   assert.equal(await favoriteFilter.getAttribute('aria-pressed'),'false');
   await favoriteFilter.click();
   await page.getByText('لا توجد متاجر مطابقة للبحث أو التصفية الحالية.',{exact:true}).waitFor();
   assert.equal(await card.count(),0);
   await account();
   await page.getByText('تسجيل الخروج',{exact:true}).click();
   await signIn([email,password]);
   await browse.click();
   await favoriteFilter.click();
   await card.waitFor();
  }
  await removeFromCard.click();
  await page.getByText('لا توجد متاجر مطابقة للبحث أو التصفية الحالية.',{exact:true}).waitFor();
  await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
  await saveFromCard.waitFor();
  await coverage.checkpoint(page);await page.goto(origin+'/store/'+store.id);
  await page.getByRole('button',{name:'حفظ في المفضلة',exact:true}).waitFor();
  let calls=0;
  await page.route('**/me/favorite-stores/'+store.id,async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   calls++;
   assert.equal((await route.fetch()).status(),200);
   return route.abort();
  });
  await page.getByRole('button',{name:'حفظ في المفضلة',exact:true}).click();
  await page.getByText('تحديث المفضلة',{exact:true}).click();
  await page.getByRole('button',{name:'إزالة من المفضلة',exact:true}).waitFor();
  await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
  await page.getByRole('button',{name:'المفضلة',exact:true}).first().click();
  await page.waitForURL(url=>url.searchParams.get('favorites')==='1');
  await page.getByRole('button',{name:store.name,exact:true}).click();
  await page.getByRole('button',{name:'إزالة من المفضلة',exact:true}).click();
  await page.getByRole('button',{name:'حفظ في المفضلة',exact:true}).waitFor();
  assert.equal(calls,1);
  const final=await request.get(origin+'/me/favorite-stores/'+store.id);
  assert.equal((await final.json()).saved,false);
  console.log('PASS authenticated favorite save recovery, navigation and removal');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error(e.message.replace(/[^\n]*password[^\n]*/gi,'[redacted]'));process.exitCode=1});
