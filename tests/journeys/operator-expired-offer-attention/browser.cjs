const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');

async function run(){
 const [origin,email,password]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:1280,height:850}});
  await serveFixtureRole(page,origin,'operator');
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  const panel=page.getByRole('region',{name:'عروض توصيل منتهية'});
  const first=panel.getByRole('button',{name:/الطلب #9290 ·/});
  await first.waitFor({timeout:30000});
  const matches=url=>url.pathname==='/operator/orders/expired-offer-attention';
  let writes=0;
  page.on('request',request=>{if(!['GET','HEAD','OPTIONS'].includes(request.method()))writes++});
  await panel.getByRole('button',{name:'عرض عروض التوصيل المنتهية'}).click();
  await page.waitForURL(url=>{const route=new URL(url.hash.slice(1),'http://fixture.invalid');return route.pathname==='/dispatch-monitor'&&route.searchParams.get('status')==='ready'&&route.searchParams.get('stage')==='expired'});
  await page.goBack();
  await first.waitFor();
  await first.click();
  await page.getByText('الطلب #9290',{exact:true}).waitFor();
  await page.locator('.ant-drawer-close').click();
  await page.goBack();
  await first.waitFor();
  const refresh=panel.getByRole('button',{name:'تحديث عروض التوصيل'});
  for(const [status,message] of [[503,'تعذر تحميل عروض التوصيل'],[403,'لا تتوفر صلاحية متابعة عروض التوصيل.']]){
   const fail=route=>route.fulfill({status,json:{}});
   await page.route(matches,fail);
   await refresh.click();
   await panel.getByText(message,{exact:true}).waitFor();
   assert.equal(await first.count(),0);
   await page.unroute(matches,fail);
   await panel.getByRole('button',{name:'إعادة المحاولة'}).click();
   await first.waitFor();
  }
  let release,started;
  const held=new Promise(resolve=>{release=resolve});
  const intercepted=new Promise(resolve=>{started=resolve});
  let count=0;
  const delay=async route=>{
   if(++count!==1){await route.continue();return}
   const response=await route.fetch();
   const data=await response.json();
   data.items[0].id=8999;
   started();
   await held;
   await route.fulfill({status:200,json:data});
  };
  await page.route(matches,delay);
  try{
   await refresh.click();
   await intercepted;
   await refresh.click();
   await first.waitFor();
   const late=page.waitForResponse(r=>matches(new URL(r.url()))&&r.status()===200);
   release();
   await late;
   await first.waitFor();
   assert.equal(await panel.getByRole('button',{name:/الطلب #8999 ·/}).count(),0);
  }finally{release();await page.unroute(matches,delay)}
  await page.clock.install();
  const manual=page.waitForResponse(r=>matches(new URL(r.url()))&&r.status()===200);
  await refresh.click();
  await manual;
  const automatic=page.waitForResponse(r=>matches(new URL(r.url()))&&r.status()===200);
  await page.clock.fastForward(30000);
  await automatic;
  await first.waitFor();
  assert.equal(writes,0);
  console.log('Operator expired offer attention, navigation, denial and recovery passed');
 }finally{await browser.close()}
}
run().catch(error=>{console.error(error);process.exitCode=1});
