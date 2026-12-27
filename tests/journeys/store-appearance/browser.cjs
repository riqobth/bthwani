const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
// Runs against an authorized synthetic local profile. Credentials arrive on stdin.
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openMerchantSettings}=require('../_shared/merchant-navigation.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
async function run(){
 const input=JSON.parse(readFileSync(0,'utf8'));
 const globalDefaults=process.argv[2]==='--fixture-global';
 const fixture=process.argv[2]==='--fixture'||globalDefaults;
 const [url,merchantCreds,operatorCreds]=fixture?input:[];
 const {origins,merchant,operator}=fixture?{origins:{merchant:url,operator:url,customer:url},merchant:merchantCreds,operator:operatorCreds}:input;
 const coverage=new BrowserCoverage();
 const browser=await launchBrowser();
 try{
  const login=async(role,origin,[email,password])=>{
   const page=await browser.newPage({viewport:{width:1200,height:850}});
   if(fixture){await serveFixtureRole(page,origin,role);await coverage.start(page,role,origin);}
   await page.goto(origin);
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   return page;
  }
  const request=async(page,origin,method,path,body)=>{
   const r=await page.request.fetch(origin+path,{method,headers:{Origin:origin},...(body?{data:body}:{})});
   assert.equal(r.status(),200,method+' '+path);
   return r.json();
  }
  const m=await login('merchant',origins.merchant,merchant);
  await m.getByRole('button',{name:'نظرة عامة',exact:true}).waitFor();
  const name='متجر اختبار المظهر '+Date.now();
  const store=await request(m,origins.merchant,'POST','/stores',{name,requestId:require('node:crypto').randomUUID()});
  const profile=await request(m,origins.merchant,'GET','/stores/'+store.id+'/draft');
  const categoryId=fixture?input[4]:input.categoryId;
  assert.ok(Number.isSafeInteger(categoryId)&&categoryId>0,'A synthetic Store category is required');
  await request(m,origins.merchant,'PUT','/stores/'+store.id+'/draft',{
   name:profile.name,revision:profile.revision,city:'عدن',address:'شارع الاختبار',categoryId,stage:'submitted'
  });
  const o=await login('operator',origins.operator,operator);
  await o.getByText('الرئيسية',{exact:true}).first().waitFor();
  const submissions=await request(o,origins.operator,'GET','/operator/store-submissions');
  const sub=submissions.find(v=>v.id===store.id);
  assert.ok(sub,'submitted store');
  await request(o,origins.operator,'POST','/operator/store-submissions/'+store.id+'/decision',{revision:sub.revision,decision:'publish',note:''});
  await coverage.checkpoint(m);await m.reload();
  await openMerchantSettings(m,'مظهر المتجر',name);
  await m.getByText('معاينة رأس المتجر',{exact:true}).waitFor();
  await m.getByRole('button',{name:'تقديم الحزم',exact:true}).click();
  await m.getByRole('button',{name:'تجربة واجهة المتجر',exact:true}).click();
  const dialog=m.getByRole('button',{name:'إغلاق التجربة',exact:true});
  await dialog.waitFor();
  const order=()=>m.getByTestId('catalog-experience').getByText(/^(حزم المتجر|العروض المروّجة)$/).allTextContents();
  assert.deepEqual(await order(),['حزم المتجر','العروض المروّجة']);
  const sample=m.getByTestId('catalog-experience');
  await sample.getByRole('button',{name:'البحث في المنتجات',exact:true}).click();
  const search=sample.getByLabel('عبارة بحث منتجات المتجر',{exact:true});
  await search.fill('عبارة غير مطابقة');
  await search.fill('');
  await sample.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
  await sample.getByText('السلة فارغة.',{exact:true}).waitFor();
  await sample.getByRole('button',{name:'إغلاق الفاتورة',exact:true}).click();
  await sample.getByRole('button',{name:'مشاركة المتجر',exact:true}).click();
  await sample.getByText('مشاركة الروابط الخارجية غير مفعّلة في المعاينة.',{exact:true}).waitFor();
  await sample.getByRole('button',{name:'حسابي',exact:true}).click();
  await sample.getByText('الحساب غير متاح في المعاينة.',{exact:true}).waitFor();
  await sample.getByRole('button',{name:/عرض توزيع التقييمات/}).click();
  await m.getByText('تقييمات العملاء',{exact:true}).waitFor();
  await m.getByRole('button',{name:'إغلاق',exact:true}).click();
  await sample.getByRole('button',{name:'معلومات المتجر والتوصيل',exact:true}).click();
  await sample.getByTestId('store-handover-choice').waitFor();
  await sample.getByRole('button',{name:/الخريطة/}).click();
  await sample.getByText('فتح الخرائط الخارجية غير مفعّل في المعاينة.',{exact:true}).waitFor();
  await sample.getByRole('button',{name:'إلغاء',exact:true}).click();
  await sample.getByRole('button',{name:'المفضلة',exact:true}).click();
  await sample.getByText('لا توجد منتجات مفضلة في المعاينة.',{exact:true}).waitFor();
  await sample.getByRole('button',{name:'كل المنتجات',exact:true}).click();
  await sample.getByRole('button',{name:'تفاصيل العرض',exact:true}).click();
  await sample.getByText('خصم تجريبي على السلة',{exact:true}).waitFor();
  assert.equal(await sample.getByRole('button',{name:'إضافة حزمة حزمة تجريبية',exact:true}).isDisabled(),true);
  await m.getByRole('button',{name:'مقارنة بالمنشور',exact:true}).click();
  assert.deepEqual(await order(),['العروض المروّجة','حزم المتجر']);
  await dialog.click();
  await m.getByRole('button',{name:'بارز',exact:true}).click();
  await m.getByRole('button',{name:'أزرق',exact:true}).click();
  await m.waitForFunction(()=>Array.from(document.querySelectorAll('input')).some(input=>input.value==='#2455E6'));
  assert.equal(await m.getByLabel('اللون بصيغة HEX').inputValue(),'#2455E6');
  await m.getByText('احفظ المسودة أولًا قبل الإرسال للمراجعة.',{exact:true}).waitFor();
  assert.equal(await m.getByRole('button',{name:'إرسال للمراجعة',exact:true}).isDisabled(),true);
  let storeSaves=0;
  await m.route(url=>url.pathname==='/stores/'+store.id+'/appearance',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   storeSaves++;assert.equal((await route.fetch()).status(),200);return route.abort();
  },{times:1});
  await m.getByRole('button',{name:'حفظ المسودة',exact:true}).click();
  await m.getByText('تعذر تأكيد العملية. أعد التحميل للتحقق.',{exact:true}).waitFor();
  assert.equal(await m.getByRole('button',{name:'إرسال للمراجعة',exact:true}).isDisabled(),true);
  assert.equal(await m.getByRole('button',{name:'حفظ المسودة',exact:true}).isDisabled(),true);
  await m.getByRole('button',{name:'إعادة التحميل',exact:true}).click();
  await m.getByRole('button',{name:'إرسال للمراجعة',exact:true}).waitFor();
  await m.waitForFunction(()=>[...document.querySelectorAll('[role="button"]')].some(el=>el.textContent.includes('إرسال للمراجعة')&&el.getAttribute('aria-disabled')!=='true'));
  assert.equal(storeSaves,1);
  await m.getByRole('button',{name:'إرسال للمراجعة',exact:true}).click();
  await m.getByText('أُرسلت للمراجعة.',{exact:true}).waitFor();
  await openOperatorSection(o,'اعتماد المتاجر');
  await o.getByLabel('البحث في قائمة مراجعة المتاجر').fill(String(store.id));
  await o.getByRole('button',{name:'مراجعة مظهر المتجر #'+store.id,exact:true}).click();
  await o.getByRole('button',{name:'تأخير الحزم',exact:true}).click();
  assert.equal(await o.getByRole('button',{name:'نشر المظهر المراجع',exact:true}).isDisabled(),true);
  await o.getByRole('button',{name:'تقديم الحزم',exact:true}).click();
  assert.equal(await o.getByRole('button',{name:'نشر المظهر المراجع',exact:true}).isDisabled(),false);
  let publishCalls=0;
  await o.route(url=>url.pathname==='/operator/stores/'+store.id+'/appearance',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   publishCalls++;assert.equal((await route.fetch()).status(),200);return route.abort();
  },{times:1});
  await o.getByRole('button',{name:'نشر المظهر المراجع',exact:true}).click();
  await o.getByText('تعذر تأكيد العملية. أعد التحميل للتحقق.',{exact:true}).waitFor();
  assert.equal(await o.getByRole('button',{name:'حفظ المسودة',exact:true}).isDisabled(),true);
  assert.equal(await o.getByRole('button',{name:'نشر المظهر المراجع',exact:true}).isDisabled(),true);
  await o.getByRole('button',{name:'إعادة التحميل',exact:true}).click();
  await o.getByText('الحالة منشور',{exact:true}).waitFor();
  assert.equal(publishCalls,1);
  const customer=await browser.newPage();
  if(fixture){await serveFixtureRole(customer,origins.customer,'customer');await coverage.start(customer,'customer',origins.customer);}
  await customer.goto(origins.customer+'/store/'+store.id);
  await customer.getByText(name,{exact:true}).first().waitFor();
  if(fixture&&input[3]){
   const live=await browser.newPage();
   await serveFixtureRole(live,origins.customer,'customer');await coverage.start(live,'customer',origins.customer);
   await live.goto(origins.customer+'/store/'+input[3]);
   await live.getByText('حزمة ترتيب الأقسام',{exact:true}).waitFor();
   await live.getByText('عرض ترتيب الأقسام',{exact:true}).waitFor();
   const liveOrder=()=>live.getByText(/^(حزم المتجر|العروض المروّجة)$/).allTextContents();
   assert.deepEqual(await liveOrder(),['حزم المتجر','العروض المروّجة']);
   await coverage.finish(live);
   await live.close();
  }
  const published=await request(customer,origins.customer,'GET','/stores/'+store.id+'/appearance/public');
  assert.deepEqual(published,{template:'featured',accent:'#2455E6',sections:['bundles','campaigns']});
  await customer.waitForFunction(title=>Array.from(document.querySelectorAll('*')).some(el=>{
   if(el.children.length||el.textContent!==title)return false;
   for(let node=el.parentElement;node;node=node.parentElement){
    if(getComputedStyle(node).backgroundColor==='rgb(36, 85, 230)')return true;
   }
   return false;
  }),name,{timeout:30000});
  const publishedState=await request(o,origins.operator,'GET','/operator/stores/'+store.id+'/appearance');
  await o.getByRole('combobox',{name:'الإصدار السابق',exact:true}).click();
  await o.getByText('إصدار '+publishedState.history[0],{exact:true}).click();
  const response= o.waitForResponse(r=>r.request().method()==='POST'&&r.url().endsWith('/operator/stores/'+store.id+'/appearance'));
  await o.getByRole('button',{name:'استرجاع الإصدار',exact:true}).click();
  assert.equal((await response).status(),200);
  const restored=await request(o,origins.operator,'GET','/operator/stores/'+store.id+'/appearance');
  assert.notEqual(restored.publishedRevision,publishedState.publishedRevision);
  assert.deepEqual(await request(customer,origins.customer,'GET','/stores/'+store.id+'/appearance/public'),published);
  await m.getByRole('button',{name:'الحساب',exact:true}).click();
  await m.getByRole('button',{name:'مظهر تطبيق التاجر',exact:true}).click();
  const personal=await request(m,origins.merchant,'GET','/merchant/appearance');
  if(personal.allowed){
   try{
    await m.getByRole('dialog').getByLabel('اللون بصيغة HEX').fill('#GGGGGG');
    await m.getByRole('dialog').getByText('أدخل لونًا بصيغة HEX صحيحة.',{exact:true}).waitFor();
    assert.equal(await m.getByRole('dialog').getByRole('button',{name:'حفظ اللون',exact:true}).isDisabled(),true);
    await m.getByRole('dialog').getByRole('button',{name:'أخضر',exact:true}).click();
    await m.waitForFunction(()=>Array.from(document.querySelectorAll('input')).some(input=>input.value==='#176344'));
    assert.equal(await m.getByRole('dialog').getByLabel('اللون بصيغة HEX').inputValue(),'#176344');
    let release;
    const gate=new Promise(resolve=>{release=resolve});
    await m.route('**/merchant/appearance',async route=>{
     if(route.request().method()==='POST'){
      await gate;assert.equal((await route.fetch()).status(),200);return route.abort();
     }
     await route.continue();
    });
    try{
     const started=m.waitForRequest(r=>r.method()==='POST'&&r.url().endsWith('/merchant/appearance'));
     await m.getByRole('dialog').getByRole('button',{name:'حفظ اللون',exact:true}).click();
     await started;
     assert.equal(await m.getByRole('button',{name:'إغلاق مظهر التطبيق',exact:true}).isDisabled(),true);
    }finally{release();}
    await m.getByText('تعذر تأكيد الحفظ. أعد التحميل للتحقق من النتيجة.',{exact:true}).waitFor();
    assert.equal(await m.getByRole('dialog').getByRole('button',{name:'حفظ اللون',exact:true}).isDisabled(),true);
    await m.unroute('**/merchant/appearance');
    await m.getByRole('dialog').getByRole('button',{name:'إعادة التحميل',exact:true}).click();
    await m.getByText('تم التحقق من حفظ اختيارك.',{exact:true}).waitFor();
    await m.getByRole('dialog').getByLabel('اللون بصيغة HEX').waitFor();
    await m.waitForFunction(()=>Array.from(document.querySelectorAll('input')).some(input=>input.value==='#176344'));
    assert.equal(await m.getByRole('dialog').getByLabel('اللون بصيغة HEX').inputValue(),'#176344');
    assert.equal((await request(m,origins.merchant,'GET','/merchant/appearance')).accent,'#176344');
    // A second writer changes the same revision before the user's request arrives.
    await m.getByRole('dialog').getByLabel('اللون بصيغة HEX').fill('#2455E6');
    await m.route('**/merchant/appearance',async route=>{
     if(route.request().method()!=='POST')return route.continue();
     const body=route.request().postDataJSON();
     assert.equal((await route.fetch({postData:JSON.stringify({...body,accent:'#633817'})})).status(),200);
     return route.continue();
    },{times:1});
    await m.getByRole('dialog').getByRole('button',{name:'حفظ اللون',exact:true}).click();
    await m.getByText('تغير المظهر. أعد التحميل لمراجعة اختيارك.',{exact:true}).waitFor();
    await m.getByRole('dialog').getByRole('button',{name:'إعادة التحميل',exact:true}).click();
    await m.getByRole('dialog').getByRole('button',{name:'استعادة الاختيار',exact:true}).click();
    await m.getByRole('dialog').locator('input[value="#2455E6"]').waitFor();
    assert.equal(await m.getByRole('dialog').getByLabel('اللون بصيغة HEX').inputValue(),'#2455E6');
    const savedPersonal=m.waitForResponse(r=>r.request().method()==='POST'&&r.url().endsWith('/merchant/appearance'));
    await m.getByRole('dialog').getByRole('button',{name:'حفظ اللون',exact:true}).click();
    assert.equal((await savedPersonal).status(),200);
    await m.getByText('حُفظ مظهر تطبيقك.',{exact:true}).waitFor();
    assert.equal((await request(m,origins.merchant,'GET','/merchant/appearance')).accent,'#2455E6');
   }finally{
    const current=await request(m,origins.merchant,'GET','/merchant/appearance');
    if(current.accent!==personal.accent)
     await request(m,origins.merchant,'POST','/merchant/appearance',{revision:current.revision,accent:personal.accent});
   }
  }else await m.getByText('التخصيص الشخصي غير متاح حالياً.',{exact:true}).waitFor();
  await m.getByRole('button',{name:'إغلاق مظهر التطبيق',exact:true}).click();
  await m.getByRole('button',{name:'الحساب',exact:true}).waitFor();
  if(fixture&&input[3]){
   await openMerchantSettings(m,'مظهر المتجر','متجر سريع');
   await m.getByRole('button',{name:'تجربة واجهة المتجر',exact:true}).click();
   const preview=m.getByTestId('catalog-experience');
   await preview.getByRole('button',{name:'حفظ منتج ترتيب الأقسام في المفضلة',exact:true}).click();
   await preview.getByRole('button',{name:'حفظ منتج معاينة إضافي في المفضلة',exact:true}).waitFor();
   await preview.getByRole('button',{name:'المفضلة',exact:true}).click();
   await preview.getByRole('button',{name:'إزالة منتج ترتيب الأقسام من المفضلة',exact:true}).waitFor();
   await preview.getByRole('button',{name:'كل المنتجات',exact:true}).click();
   await preview.getByRole('button',{name:'إضافة منتج معاينة إضافي',exact:true}).click();
   await preview.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
   await preview.getByText(/منتج معاينة إضافي × 1/).waitFor();
   await preview.getByRole('button',{name:'إغلاق التجربة',exact:true}).click();
  }
  console.log('PASS Merchant draft, Operator publication and restoration, Customer rendering and account appearance');
  if(globalDefaults){
   // Global publication is exercised only against the disposable database.
   const defaultsPath='/operator/appearance/store-default';
   const publicPath='/stores/'+store.id+'/appearance/public';
   const initial=await request(o,origins.operator,'GET',defaultsPath);
   assert.equal((await m.request.get(origins.merchant+defaultsPath)).status(),403);
   const publishColor=async color=>{
    const before=await request(customer,origins.customer,'GET',publicPath);
    const current=await request(o,origins.operator,'GET',defaultsPath);
    const saved=await request(o,origins.operator,'POST',defaultsPath,{
     revision:current.revision,command:'save',value:{...current.draft,accent:color}
    });
    assert.deepEqual(await request(customer,origins.customer,'GET',publicPath),before);
    const published=await request(o,origins.operator,'POST',defaultsPath,{revision:saved.revision,command:'publish'});
    assert.equal((await request(customer,origins.customer,'GET',publicPath)).accent,color);
    return published;
   };
   // Exercise the actual Operator editor before the remaining contract checks.
   await o.keyboard.press('Escape');
   await openOperatorSection(o,'محرر المظهر');
   await o.getByText('المظهر العام لجميع المتاجر',{exact:true}).click();
   const color=o.locator('#global-store-appearance-hex');
   await color.waitFor();
   const editor=o.locator('.ant-card').filter({has:color}).last();
   const before=await request(customer,origins.customer,'GET',publicPath);
   await color.fill('#176344');
   const publish=editor.getByRole('button',{name:'نشر المظهر العام',exact:true});
   assert.equal(await publish.isDisabled(),true);
   await editor.getByRole('button',{name:'حفظ المسودة',exact:true}).click();
   await editor.getByText('حُفظت المسودة.',{exact:true}).waitFor();
   assert.deepEqual(await request(customer,origins.customer,'GET',publicPath),before);
   await publish.click();
   await o.getByRole('button',{name:'تأكيد النشر',exact:true}).click();
   await editor.getByText('نُشر المظهر العام.',{exact:true}).waitFor();
   const first=await request(o,origins.operator,'GET',defaultsPath);
   assert.equal((await request(customer,origins.customer,'GET',publicPath)).accent,'#176344');
   assert.notEqual(first.publishedRevision,initial.publishedRevision);
   const second=await publishColor('#633817');
   await editor.getByRole('button',{name:'إعادة التحميل',exact:true}).click();
   await editor.getByRole('combobox',{name:'الإصدار العام السابق'}).click();
   await o.getByText('إصدار '+first.publishedRevision,{exact:true}).click();
   await editor.getByRole('button',{name:'استرجاع الإصدار',exact:true}).click();
   await o.getByRole('button',{name:'تأكيد الاسترجاع',exact:true}).click();
   await editor.getByText('اُستعيد المظهر العام.',{exact:true}).waitFor();
   const restored=await request(o,origins.operator,'GET',defaultsPath);
   assert.notEqual(restored.publishedRevision,second.publishedRevision);
   assert.deepEqual(restored.published,first.published);
   assert.deepEqual(await request(customer,origins.customer,'GET',publicPath),first.published);
   console.log('PASS global Store appearance isolates drafts, publishes and restores the exact version');
  }
 }finally{try{if(fixture)await coverage.finishAll()}finally{await browser.close()}}
}
run().catch(e=>{console.error(e);process.exitCode=1});
