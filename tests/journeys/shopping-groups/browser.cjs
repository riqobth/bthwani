const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

async function main(){
 const [origin,operator,captain,customer,first,second]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const button=(p,name)=>p.getByRole('button',{name,exact:true});
 let stage='login',op;
 async function login(role,credentials,width){
  const page=await browser.newPage({viewport:{width,height:850}});
  page.setDefaultTimeout(25000);
  await serveFixtureRole(page,origin,role);
  await page.goto(origin+(role==='customer'?'/?account=1':'/'));
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
  await button(page,'دخول').click();
  if(role==='operator')await page.getByLabel('البحث في الأقسام والمتاجر والحملات وحالات الدعم',{exact:true}).waitFor();
  if(role==='customer')await button(page,'تسجيل الخروج').waitFor();
  return page;
 }
 try{
  op=await login('operator',operator,1280);
  await openOperatorSection(op,'التسوق العالمي المساعد');
  stage='select group';
  await op.getByRole('checkbox',{name:new RegExp('^'+first+' ·')}).check();
  await op.getByRole('checkbox',{name:new RegExp('^'+second+' ·')}).check();
  await op.getByRole('combobox',{name:'الكابتن والمركبة'}).click();
  await op.locator('.ant-select-item-option').first().click();
  let group;
  const groupRoute=u=>u.pathname==='/operator/shopping/groups';
  await op.route(groupRoute,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   const response=await route.fetch();assert.equal(response.status(),200);
   group=(await response.json()).id;await route.abort('failed');
  });
  await button(op,'إرسال عرض المجموعة').click();
  await button(op,'إعادة محاولة العملية المحفوظة').waitFor();
  assert.ok(group);
  await op.unroute(groupRoute);
  await button(op,'إعادة محاولة العملية المحفوظة').click();
  await op.getByText('مجموعة '+group,{exact:false}).first().waitFor();

  stage='captain accepts';
  const cap=await login('captain',captain,390);
  await button(cap,'المزيد').waitFor();
  await button(cap,'المزيد').click();await button(cap,'التسوق العالمي').click();
  await button(cap,'قبول المجموعة').click();
  await cap.getByText('مجموعة '+group+' · مجموعة مقبولة',{exact:true}).waitFor();

  stage='hub release with lost response';
  await button(op,'تحديث العهدة').click();
  const note=id=>op.getByLabel('دليل العهدة '+id,{exact:true});
  const hubCard=id=>op.getByRole('group',{name:'طرد الطلب '+id,exact:true});
  await note(first).fill('sealed browser first');
  await op.route(u=>u.pathname.endsWith('/items/'+first+'/release'),async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await hubCard(first).getByRole('button',{name:'تسجيل التسليم للكابتن',exact:true}).click();
  await button(op,'إعادة محاولة العهدة نفسها').click();
  stage='captain acknowledges first';
  await button(cap,'تحديث المجموعات').click();
  const capItem=id=>cap.getByText('طلب '+id+' · بانتظار تأكيد استلامك',{exact:true}).locator('..');
  await capItem(first).getByRole('button',{name:'تأكيد استلام الطرد من المركز',exact:true}).click();
  stage='second release and acknowledgement';
  await button(op,'تحديث العهدة').click();
  await note(second).fill('sealed browser second');
  await hubCard(second).getByRole('button',{name:'تسجيل التسليم للكابتن',exact:true}).click();
  await button(cap,'تحديث المجموعات').click();
  await capItem(second).getByRole('button',{name:'تأكيد استلام الطرد من المركز',exact:true}).click();
  stage='private destination';
  const firstTransit=cap.getByText('طلب '+first+' · في عهدتك',{exact:true}).locator('..');
  await firstTransit.getByRole('button',{name:'عرض الوجهة ورمز التسليم',exact:true}).click();
  const codeText=cap.getByText(/^رمز التسليم: [0-9A-F]{8}$/);
  await codeText.waitFor();
  const code=(await codeText.innerText()).match(/[0-9A-F]{8}$/)[0];
  assert.ok(code);
  stage='customer confirmation with lost response';
  const buyer=await login('customer',customer,390);
  await button(buyer,'التسوق العالمي المساعد').click();
  const delivery=buyer.getByText('طلب '+first,{exact:true}).locator('..');
  await delivery.getByLabel('رمز التسليم',{exact:true}).fill(code);
  await buyer.route(u=>u.pathname.endsWith('/items/'+first+'/confirm'),async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await delivery.getByRole('button',{name:'تأكيد استلام الطرد',exact:true}).click();
  await buyer.getByText('طلب رقم '+first+' · تم التسليم',{exact:true}).waitFor();
  stage='physical return';
  await button(cap,'تحديث المجموعات').click();
  const secondTransit=cap.getByText('طلب '+second+' · في عهدتك',{exact:true}).locator('..');
  await secondTransit.getByRole('button',{name:'بدء إعادة الطرد للمركز',exact:true}).click();
  await button(op,'تحديث العهدة').click();
  await note(second).fill('received back sealed');
  await hubCard(second).getByRole('button',{name:'تأكيد حيازة المركز للطرد',exact:true}).click();
  await op.getByText('مجموعة '+group,{exact:false}).first().waitFor();
  stage='shopping attention and exact evidence';
  await openOperatorSection(op,'الرئيسية');
  const attention=op.getByRole('region',{name:'متابعة عهدة التسوق'});
  const item=attention.getByText('طلب تسوق #'+first+' · السياسة المالية مطلوبة',{exact:true}).locator('..');
  await item.waitFor();
  const policyRequest=op.waitForRequest(r=>new URL(r.url()).pathname==='/operator/finance/shopping-evidence');
  await button(attention,'تحديث العهدة').click();
  assert.equal(new URL((await policyRequest).url()).searchParams.get('state'),'policy_required');
  await item.waitFor();
  if(process.env.BTHWANI_ATTENTION_SCREENSHOT)await attention.screenshot({path:process.env.BTHWANI_ATTENTION_SCREENSHOT});
  assert.equal(await attention.getByText('طلب تسوق #'+second+' · السياسة المالية مطلوبة',{exact:true}).count(),0);
  const evidenceButton=attention.getByRole('button',{name:/مراجعة دليل التسليم/}).first();
  const evidenceId=Number((await evidenceButton.innerText()).match(/\d+$/)[0]);
  const evidenceRoute=u=>u.pathname==='/operator/finance/shopping-evidence';
  await op.route(evidenceRoute,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
  await button(attention,'تحديث العهدة').click();
  await attention.getByText('تعذّر تحميل أدلة التسوق.',{exact:true}).waitFor();
  assert.equal(await item.count(),0);
  await attention.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
  await item.waitFor();
  await op.route(evidenceRoute,route=>route.fulfill({status:403,json:{error:'forbidden'}}),{times:1});
  await button(attention,'تحديث العهدة').click();
  await attention.getByText('لا تتوفر صلاحية قراءة أدلة التسوق.',{exact:true}).waitFor();
  assert.equal(await item.count(),0);
  await attention.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
  await item.waitFor();
  let release,started;
  const held=new Promise(resolve=>{release=resolve});
  const ready=new Promise(resolve=>{started=resolve});
  await op.route(evidenceRoute,async route=>{
   const response=await route.fetch();started();await held;
   await route.fulfill({response,json:{items:[],next:null}});
  },{times:1});
  await button(attention,'تحديث العهدة').click();
  await ready;
  await button(attention,'تحديث العهدة').click();
  await item.waitFor();
  const staleResponse=op.waitForResponse(r=>r.url().includes('/operator/finance/shopping-evidence')&&r.status()===200);
  release();
  await (await staleResponse).finished();
  await op.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
  await item.waitFor();
  await evidenceButton.click();
  await op.waitForURL(url=>{
   const route=new URL(url.hash.slice(1),url.origin);
   return route.pathname==='/ledger'&&route.searchParams.get('evidenceId')===String(evidenceId);
  },{waitUntil:'commit'});
  const ledger=op.getByRole('region',{name:'أدلة التسوق العالمي'});
  await ledger.getByText('دليل '+evidenceId+' · طلب '+first+' · تسليم مؤكد',{exact:true}).waitFor();
  assert.equal(await ledger.getByText('طلب '+second,{exact:false}).count(),0);
  console.log(JSON.stringify({group,attention:true}));
 }catch(e){throw new Error('Stage '+stage+' at '+(op?.url()??'login')+': '+e.message)}
 finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1});
