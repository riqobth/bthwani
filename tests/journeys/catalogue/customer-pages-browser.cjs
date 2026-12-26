const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
async function run(){
 const [origin,storeId,lastId,[email,password],firstId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:430,height:850}});
  const pages=[];
  const imageReads=[];
  page.on('response',r=>{
   const url=new URL(r.url());
   if(url.pathname.endsWith('/items')&&url.searchParams.has('afterId'))pages.push(url.searchParams.get('afterId'));
   if(url.pathname.endsWith('/item-images'))imageReads.push(url.searchParams.get('itemIds'));
  });
  await serveFixtureRole(page,origin,'customer');
  await coverage.start(page,'customer',origin);
  await page.goto(origin+'/?account=1');
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
  const firstImage=page.waitForResponse(r=>new URL(r.url()).pathname.includes('/items/'+firstId+'/images/')&&r.status()===200);
  await coverage.checkpoint(page);await page.goto(origin+'/store/'+storeId);
  const offers=page.getByTestId(/^market-offer-/);
  await offers.first().waitFor();
  assert.equal(await offers.count(),24);
  assert.equal(pages[0],'0');
  await offers.first().scrollIntoViewIfNeeded();
  await firstImage;
  const next=page.getByRole('button',{name:'الصفحة التالية للمنتجات',exact:true});
  await next.click();
  await page.getByRole('status').filter({hasText:'صفحة 2'}).waitFor();
  await next.click();
  const last=page.getByTestId('market-offer-'+lastId);
  await last.waitFor();
  assert.equal(await offers.count(),2);
  const searchedImage=page.waitForResponse(r=>new URL(r.url()).pathname.endsWith('/item-images')&&
   (new URL(r.url()).searchParams.get('itemIds')??'').split(',').includes(String(lastId)));
  assert.equal(pages.length,3);
  const searched=page.waitForResponse(r=>new URL(r.url()).searchParams.get('q')==='صنف الصفحة 49');
  await require('../_shared/store-search.cjs').searchStore(page,'صنف الصفحة 49');
  assert.equal((await searched).status(),200);
  await last.waitFor();
  await searchedImage;
  await last.getByRole('button',{name:/^إضافة /}).click();
  await last.getByLabel(/^كمية /).waitFor();
  assert.equal(await last.getByLabel(/^كمية /).inputValue(),'1');
  const restored=page.waitForResponse(r=>{
   const url=new URL(r.url());
   return url.pathname===`/public/stores/${storeId}/items`&&url.searchParams.get('itemIds')===String(lastId);
  });
  await coverage.checkpoint(page);await page.reload();
  const lookup=await restored;
  assert.equal(lookup.status(),200);
  assert.equal((await lookup.json())[0].id,lastId);
  await page.getByRole('button',{name:'خيارات العرض',exact:true}).click();
  await page.getByRole('button',{name:'ترتيب المنتجات',exact:true}).click();
  await page.getByRole('button',{name:'الأقل سعرًا لكل عملة',exact:true}).click();
  await last.waitFor();
  assert.equal(await page.getByLabel('كمية صنف الصفحة 49').inputValue(),'1');
  assert.ok(imageReads.length&&imageReads.every(ids=>ids&&ids.split(',').length<=24));
  console.log('Customer bounded pages, remote search, cart and full ordering passed');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
run().catch(e=>{console.error(e);process.exitCode=1});
