// Merchant attention uses the full authorized Store and opens the existing order.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const path=require('node:path');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');

async function run(){
 const [origin,email,password,storeName,storeId,actionableId]=JSON.parse(readFileSync(0,'utf8'));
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
  const overview=page.getByTestId('merchant-order-attention');
  const suggestion=overview.getByRole('button',{name:/طلب #\d+ ·/}).first();
  await suggestion.waitFor();
  if(process.env.BTHWANI_DASHBOARD_SCREENSHOTS){
   for(const width of [430,1200]){
    await page.setViewportSize({width,height:850});
    await overview.screenshot({path:path.join(process.env.BTHWANI_DASHBOARD_SCREENSHOTS,'merchant-attention-'+width+'.png')});
   }
   await page.setViewportSize({width:430,height:850});
  }
  const suggestedText=await suggestion.innerText();
  const suggestedId=Number(suggestedText.match(/#(\d+)/)[1]);
  assert.equal(suggestedId,actionableId,'The oldest eligible order is the dashboard action');
  const opened=page.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+storeId+'/orders/'+suggestedId);
  await suggestion.click();
  assert.equal((await opened).status(),200);
  await page.getByText('نتيجة البحث عن الطلب رقم '+suggestedId,{exact:true}).waitFor();
  const card=page.getByText(new RegExp('طلب #'+suggestedId+' —')).locator('..');
  const accepted=page.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+storeId+'/orders/'+suggestedId+'/transition'&&r.request().method()==='POST');
  await card.getByRole('button',{name:'قبول الطلب',exact:true}).click();
  const acceptedResponse=await accepted;
  assert.equal(acceptedResponse.status(),200);
  assert.equal((await acceptedResponse.json()).status,'accepted');
  const first=page.waitForResponse(r=>matches(new URL(r.url()))&&r.status()===200);
  await page.getByRole('button',{name:'العودة إلى قائمة الطلبات',exact:true}).click();
  const response=await first;
  const attention=await response.json();
  assert.equal(attention.storeId,storeId);
  assert.equal(attention.more,true);
  const item=attention.items.find(row=>row.reason==='accept'&&row.orderId>=9200&&row.orderId<9225);
  assert.ok(item,'An older pending order must appear in Store attention');
  const panel=page.getByTestId('merchant-order-attention');
  const open=panel.getByRole('button',{name:new RegExp('طلب #'+item.orderId+' ·')});
  await open.waitFor();
  let attentionReads=0;
  page.on('request',request=>{if(matches(new URL(request.url())))attentionReads++});
  for(const label of ['طلبات المتجر السابقة','طلبات قيد التنفيذ']){
   const read=page.waitForResponse(r=>new URL(r.url()).pathname==='/stores/'+storeId+'/orders/page'&&r.status()===200);
   await page.getByRole('button',{name:label,exact:true}).click();
   await read;
  }
  await open.waitFor();
  assert.equal(attentionReads,0,'Changing the order filter must preserve the independent attention read');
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
  let release,started;
  const held=new Promise(resolve=>{release=resolve});
  const intercepted=new Promise(resolve=>{started=resolve});
  let delayed=false;
  const delay=async route=>{
   if(delayed)return route.continue();
   delayed=true;
   const response=await route.fetch();
   const data=await response.json();
   data.items[0].orderId=8999;
   started();
   await held;
   await route.fulfill({response,json:data});
  };
  await page.route(matches,delay);
  try{
   await refresh.click();
   await intercepted;
   const latest=page.waitForResponse(r=>matches(new URL(r.url()))&&r.status()===200);
   await refresh.click();
   await latest;
   const late=page.waitForResponse(r=>matches(new URL(r.url()))&&r.status()===200);
   release();
   await late;
   await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
   assert.equal(await panel.getByRole('button',{name:/طلب #8999 ·/}).count(),0);
  }finally{release();await page.unroute(matches,delay)}
  await page.clock.install();
  const manual=page.waitForResponse(r=>matches(new URL(r.url()))&&r.status()===200);
  await refresh.click();
  await manual;
  const automatic=page.waitForResponse(r=>matches(new URL(r.url()))&&r.status()===200);
  await page.clock.fastForward(30000);
  await automatic;
  assert.equal(writes,0,'Reading and navigating must not write orders');
  console.log('Merchant Store order attention, exact lookup, denial and recovery passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
