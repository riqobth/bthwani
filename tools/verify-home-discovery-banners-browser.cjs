const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {context,page,origin}=await login(browser,'customer');
  await page.setViewportSize({width:390,height:844});
  const digest='a'.repeat(64),now=new Date().toISOString();
  await context.route(url=>url.pathname.endsWith('/content/banners')&&url.searchParams.get('placement')==='discovery',route=>route.fulfill({json:[1,2].map(id=>({id,title:`إعلان ${id}`,subtitle:'',ctaLabel:'',placement:'discovery',destination:{kind:'browse'},tone:'info',status:'published',sortOrder:id,revision:1,createdAt:now,updatedAt:now,image:{digest,alt:`صورة إعلان ${id}`}}))}));
  await context.route(url=>url.pathname.includes('/content/banners/')&&url.pathname.includes('/images/'),route=>route.fulfill({path:'infra/dev/demo/media/home-parcels.jpg',contentType:'image/jpeg'}));
  await page.goto(origin+'/');
  const rail=page.getByTestId('customer-merchandising-banners');
  await rail.waitFor({timeout:60000});
  assert.equal(await page.getByText('تذكير سلتك',{exact:true}).isVisible(),false);
  assert.equal(await page.getByText(/متاجر مفتوحة الآن:/).isVisible(),false);
  assert.equal(await rail.getByRole('link').count(),2);
  await audit(page,rail);
  const toggle=rail.getByRole('switch',{name:'التبديل التلقائي لإعلانات الرئيسية'});
  assert.equal(await toggle.getAttribute('aria-checked'),'true');
  await page.waitForFunction(()=>Math.abs(document.querySelector('[data-testid="customer-merchandising-banners"] [tabindex="0"]').scrollLeft)>30,{},{timeout:15000});
  await toggle.click();
  assert.equal(await toggle.getAttribute('aria-checked'),'false');
  assert.equal(await rail.getByText('إيقاف التبديل التلقائي',{exact:true}).count(),0);
  await rail.getByRole('link',{name:'فتح وجهة اللافتة: إعلان 2'}).click();
  await page.waitForURL(/browse=1/);
  console.log('PASS top banner RTL automatic movement, pause and destination');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1});
