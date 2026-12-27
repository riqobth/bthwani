const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

async function verify(){
 const [origin,operator,customer,legacy]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 let stage='login';
 const pages=[];
 const button=(p,name)=>p.getByRole('button',{name,exact:true});
 async function snapshot(p,name){
  const dir=process.env.BTHWANI_SHOPPING_SCREENSHOT_DIR;
   if(dir){
    await p.waitForTimeout(600);
    await p.screenshot({path:path.join(dir,name+'.png'),fullPage:true});
   }
 }
 async function login(role,credentials){
  const p=await browser.newPage({viewport:role==='customer'?{width:390,height:844}:{width:1280,height:850}});
  pages.push(p);
  p.setDefaultTimeout(20000);
  await serveFixtureRole(p,origin,role);
  await p.goto(origin+(role==='customer'?'/?account=1':'/'));
  await p.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
  await p.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
  await button(p,'دخول').click();
  if(role==='customer')await button(p,'تسجيل الخروج').waitFor();
  else await p.getByLabel('البحث في الأقسام والمتاجر والحملات وحالات الدعم',{exact:true}).waitFor();
  return p;
 }
 try{
  const c=await login('customer',customer);
  stage='service discovery';
  for(const name of ['وصل لي','خدمة نقل الركاب','الشراء من المواقع العالمية']){
   assert.equal(await button(c,name).count(),0,'Services must not appear in the account menu');
  }
  await snapshot(c,'account-without-services');
  await c.goto(origin+'/');
  await button(c,'كل التصنيفات').click();
  for(const name of ['وصل لي','نقل الركاب','الشراء من المواقع العالمية']){
   await button(c,name).last().waitFor();
  }
  await snapshot(c,'service-categories');
  await c.setViewportSize({width:1280,height:850});
  for(const name of ['وصل لي','نقل الركاب','الشراء من المواقع العالمية'])await button(c,name).last().waitFor();
  await c.setViewportSize({width:390,height:844});
  await button(c,'وصل لي').last().click();
  await c.waitForURL(/parcels=1/);
  await c.goto(origin+'/');
  await button(c,'كل التصنيفات').click();
  await button(c,'نقل الركاب').last().click();
  await c.waitForURL(/rides=1/);
  await c.goto(origin+'/');
  await button(c,'كل التصنيفات').click();
  await button(c,'الشراء من المواقع العالمية').last().click();
  stage='customer creation and lost response';
  await button(c,'طلب تسوق جديد').click();
  for(const site of ['موقع الاختبار الأول','موقع الاختبار الثاني','موقع الاختبار الثالث'])await button(c,site).waitFor();
  await snapshot(c,'customer-shopping-form');
  await button(c,'موقع الاختبار الثالث').click();
  await c.getByLabel('رابط المنتج',{exact:true}).fill('https://shopping.example/item/browser');
  await button(c,'إرسال الطلب').click();
  await c.getByText('أدخل رابط HTTPS صالحًا من الموقع المحدد أو اختر الموقع المطابق للرابط.',{exact:true}).waitFor();
  await button(c,'موقع الاختبار الأول').click();
  await c.getByLabel('الخيارات (اختياري)',{exact:true}).fill('blue');
  await c.getByLabel('الكمية',{exact:true}).fill('2');
  await c.getByText('Synthetic home · Synthetic area · Changed street',{exact:true}).waitFor();
  await button(c,'تغيير العنوان').click();
  await button(c,'Synthetic home · Synthetic area · Changed street').click();
  let created;
  const createPath=u=>u.pathname==='/shopping/requests';
  await c.route(createPath,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   const response=await route.fetch();assert.equal(response.status(),201);
   created=await response.json();await route.abort('failed');
  });
  await button(c,'إرسال الطلب').click();
  await c.getByText('لم تتأكد نتيجة الإرسال. تحقّق من الطلب المحفوظ قبل إعادة المحاولة.',{exact:true}).waitFor();
  assert.ok(created);
  await c.unroute(createPath);
  stage='recover after reload';
  await c.reload();
  await c.getByText('تم العثور على الطلب المحفوظ رقم '+created.id+'.',{exact:true}).waitFor();
  const op=await login('operator',operator);
  stage='operator discovery destination';
  await openOperatorSection(op,'تصنيفات الصفحة الرئيسية');
  const shoppingCategory=op.getByRole('row').filter({
   has:op.getByRole('cell',{name:'الشراء من المواقع العالمية',exact:true})
  }).filter({hasNotText:'تسوق اختبار الظهور'});
  await shoppingCategory.waitFor();
  await shoppingCategory.getByRole('button',{name:'تعديل',exact:true}).click();
  const categoryEditor=op.getByRole('dialog',{name:'تعديل التصنيف',exact:true});
  await categoryEditor.getByLabel('وجهة التصنيف',{exact:true}).click();
  await op.locator('.ant-select-item-option').filter({hasText:'الشراء من المواقع العالمية'}).last().waitFor();
  await categoryEditor.getByLabel('وجهة التصنيف',{exact:true}).press('Escape');
  await categoryEditor.getByRole('button',{name:'إغلاق',exact:true}).last().click();
  stage='operator site publication recovery';
  await openOperatorSection(op,'الشراء من المواقع العالمية');
  await button(op,'إضافة موقع').click();
  const siteForm=op.locator('form').filter({has:op.getByLabel('نطاق الموقع',{exact:true})});
  await op.getByLabel('اسم الموقع',{exact:true}).fill('Browser synthetic');
  await op.getByLabel('نطاق الموقع',{exact:true}).fill('browser-shopping.example');
  await op.getByRole('switch',{name:'إتاحة الموقع للطلبات الجديدة'}).click();
  await op.getByRole('checkbox',{name:'أؤكد اعتماد هذا النطاق لإتاحته للطلبات الجديدة'}).check();
  await op.route(u=>u.pathname==='/operator/shopping/sites',async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);
   const createdSite=await response.json();
   const changed=await op.request.put(origin+'/operator/shopping/sites/'+createdSite.id,{headers:{Origin:origin},data:{
    name:'Browser synthetic changed',domain:createdSite.domain,active:false,revision:createdSite.revision,
   }});
   assert.equal(changed.status(),200);
   await route.abort('failed');
  },{times:1});
  await siteForm.locator('button[type="submit"]').click();
  await op.getByText('لم تتأكد نتيجة الحفظ. أعد محاولة العملية المحفوظة للتحقق.',{exact:true}).waitFor();
  await op.reload();
  await openOperatorSection(op,'الشراء من المواقع العالمية');
  await button(op,'إعادة محاولة العملية المحفوظة').click();
  const siteRow=(name,domain,state)=>op.locator('.ant-list-item').filter({hasText:name+' · '+domain+' · '+state});
  await siteRow('Browser synthetic changed','browser-shopping.example','متوقف').waitFor();
  stage='publish and withdraw named sites';
  const presets=[['شي إن','shein.com'],['علي بابا','alibaba.com'],['نون','noon.com']];
  const setSiteActive=async (name,domain,active)=>{
   const state=active?'متوقف':'نشط';
   const row=siteRow(name,domain,state);
   await row.getByRole('button',{name:'تعديل',exact:true}).click();
   await siteForm.getByRole('switch',{name:'إتاحة الموقع للطلبات الجديدة'}).click();
   if(active)await siteForm.getByRole('checkbox',{name:'أؤكد اعتماد هذا النطاق لإتاحته للطلبات الجديدة'}).check();
   await siteForm.getByRole('button',{name:'حفظ',exact:true}).click();
   await siteRow(name,domain,active?'نشط':'متوقف').waitFor();
  };
  for(const [name,domain] of presets)await setSiteActive(name,domain,true);
  await c.reload();
  await button(c,'طلب تسوق جديد').click();
  for(const [name] of presets){
   await button(c,name).click();
   assert.equal(await button(c,name).getAttribute('aria-pressed'),'true');
  }
  for(const [name,domain] of presets)await setSiteActive(name,domain,false);
  await c.reload();
  await button(c,'طلب تسوق جديد').click();
  for(const [name] of presets)assert.equal(await button(c,name).count(),0);
  stage='operator quote';
  const card=op.locator('.ant-card').filter({has:op.getByText('طلب #'+created.id,{exact:true})}).first();
  await card.getByRole('button',{name:'مراجعة وإصدار عرض',exact:true}).click();
  await op.getByLabel('العملة',{exact:true}).fill('USD');
  await op.getByLabel('تكلفة المنتج',{exact:true}).fill('50.00');
  await op.getByLabel('الشحن الدولي',{exact:true}).fill('2.00');
  await op.getByLabel('الرسوم والضرائب',{exact:true}).fill('0');
  await op.getByLabel('التوصيل المحلي',{exact:true}).fill('1.00');
  await op.getByLabel('انتهاء العرض بتوقيت اليمن',{exact:true}).fill('2090-01-01T12:00');
  await op.getByLabel('التسليم المتوقع بتوقيت اليمن',{exact:true}).fill('2090-01-05T12:00');
  await op.getByRole('checkbox',{name:'راجعت توفر المنتج والخيارات والتكاليف'}).check();
  await snapshot(op,'operator-quote');
  await op.route(u=>u.pathname==='/operator/shopping/requests/'+created.id+'/quote',async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await button(op,'إصدار العرض').click();
  await op.getByText('تم التحقق من إصدار العرض.',{exact:true}).waitFor();
  stage='customer accepts reviewed quote';
  await c.reload();
  await c.getByText('طلب رقم '+created.id+' · عرض بانتظار موافقتك',{exact:true}).waitFor();
  await snapshot(c,'customer-quote');
  const requestCard=c.getByText('طلب رقم '+created.id+' · عرض بانتظار موافقتك',{exact:true}).locator('..');
  await requestCard.getByText(/^صلاحية العرض بتوقيت اليمن · /).waitFor();
  await c.route(u=>u.pathname==='/shopping/requests/'+created.id+'/accept-quote',async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await requestCard.getByRole('button',{name:'قبول العرض المعروض',exact:true}).click();
  await c.getByText('طلب رقم '+created.id+' · تم قبول العرض',{exact:true}).waitFor();
  await c.getByText('تم التحقق من قبول العرض.',{exact:true}).waitFor();
  stage='purchase intent after lost response';
  await button(op,'تحديث الطلبات').click();
  await card.getByRole('button',{name:'تسجيل نية الشراء',exact:true}).click();
  await op.route(u=>u.pathname==='/operator/shopping/requests/'+created.id+'/purchase-intent',async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await card.getByRole('button',{name:'حفظ نية الشراء',exact:true}).click();
  await card.getByText('جارٍ الشراء',{exact:true}).waitFor();
  stage='unknown purchase and reconciliation';
  await card.getByRole('button',{name:'مراجعة محاولة الشراء',exact:true}).click();
  await card.getByLabel('رمز دليل النتيجة',{exact:true}).fill('timeout');
  await card.getByRole('checkbox',{name:'راجعت دليل النتيجة'}).check();
  await op.route(u=>u.pathname==='/operator/shopping/requests/'+created.id+'/purchase-outcome',async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await card.getByRole('button',{name:'تسجيل النتيجة',exact:true}).click();
  await card.getByText('نتيجة غير محسومة',{exact:true}).waitFor();
  await card.getByRole('button',{name:'مراجعة محاولة الشراء',exact:true}).click();
  await card.getByLabel('النتيجة الموثقة',{exact:true}).click();
  await op.getByText('شراء مؤكد',{exact:true}).click();
  await card.getByLabel('مرجع الشراء الموثق',{exact:true}).fill('SYNTH-BROWSER-1');
  await card.getByRole('checkbox',{name:'راجعت دليل النتيجة'}).check();
  await card.getByRole('button',{name:'تسجيل النتيجة',exact:true}).click();
  await card.getByText('تم الشراء',{exact:true}).waitFor();
  stage='hub receipt after lost response';
  const hubCard=op.locator('.ant-card').filter({has:op.getByText('شحنة الطلب #'+created.id,{exact:true})}).first();
  await hubCard.getByLabel('حالة الطرد عند الاستلام',{exact:true}).fill('sealed browser box');
  await hubCard.getByRole('checkbox',{name:'تحققت من مرجع الشراء وحالة الطرد'}).check();
  await op.route(u=>u.pathname==='/operator/shopping/requests/'+created.id+'/hub-receipt',async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await hubCard.getByRole('button',{name:'تسجيل الاستلام',exact:true}).click();
  await hubCard.getByText('تم الاستلام',{exact:true}).waitFor();
  await c.reload();
  await c.getByText('طلب رقم '+created.id+' · وصل إلى المركز',{exact:true}).waitFor();
  stage='one-time destination';
  await button(c,'طلب تسوق جديد').click();
  await c.getByLabel('رابط المنتج',{exact:true}).fill('https://shopping.example/manual-browser');
  assert.equal(await button(c,'موقع الاختبار الأول').getAttribute('aria-pressed'),'true');
  await button(c,'تغيير العنوان').click();
  await button(c,'عنوان لمرة واحدة').click();
  await button(c,'Synthetic city — Synthetic area').click();
  await c.getByLabel('اسم المستلم',{exact:true}).fill('Browser recipient');
  await c.getByLabel('عنوان التوصيل',{exact:true}).fill('Browser street');
  const manualResponse=c.waitForResponse(r=>new URL(r.url()).pathname==='/shopping/requests'&&r.request().method()==='POST');
  await button(c,'إرسال الطلب').click();
  const manual=await (await manualResponse).json();
  await c.getByText('طلب رقم '+manual.id+' · بانتظار المراجعة',{exact:true}).waitFor();
  stage='legacy attachment after lost response';
  const legacyCard=c.getByText('طلب رقم '+legacy+' · بانتظار المراجعة',{exact:true}).locator('..');
  await legacyCard.getByRole('button',{name:'إضافة وجهة التسليم',exact:true}).click();
  await legacyCard.getByRole('button',{name:'تغيير العنوان',exact:true}).click();
  await legacyCard.getByRole('button',{name:'Synthetic home · Synthetic area · Changed street',exact:true}).click();
  await c.route(u=>u.pathname==='/shopping/requests/'+legacy+'/destination',async route=>{
   const response=await route.fetch();assert.equal(response.status(),200);await route.abort('failed');
  },{times:1});
  await legacyCard.getByRole('button',{name:'حفظ الوجهة وطلب عرض جديد',exact:true}).click();
  await c.getByText('تم التحقق من حفظ وجهة التسليم. يلزم عرض جديد.',{exact:true}).waitFor();
  console.log(JSON.stringify({id:created.id,manualId:manual.id}));
 }catch(error){
  const views=await Promise.all(pages.map(p=>p.locator('body').innerText().catch(()=>'')));
  throw new Error(stage+': '+error.stack+'\n'+views.map(v=>v.slice(0,2200)).join('\n---\n'));
 }
 finally{await browser.close()}
}
verify().catch(error=>{console.error(error);process.exitCode=1});
