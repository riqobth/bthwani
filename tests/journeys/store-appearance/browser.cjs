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
   if(fixture)await serveFixtureRole(page,origin,role);
   await page.goto(origin);
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   if(fixture)await coverage.start(page,role,origin);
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
  await request(m,origins.merchant,'PUT','/stores/'+store.id+'/draft',{...profile,city:'عدن',address:'شارع الاختبار',activity:'بقالة',stage:'submitted'});
  const o=await login('operator',origins.operator,operator);
  await o.getByText('مركز العمليات',{exact:true}).first().waitFor();
  const submissions=await request(o,origins.operator,'GET','/operator/store-submissions');
  const sub=submissions.find(v=>v.id===store.id);
  assert.ok(sub,'submitted store');
  await request(o,origins.operator,'POST','/operator/store-submissions/'+store.id+'/decision',{revision:sub.revision,decision:'publish_direct',note:''});
  await m.reload();
  await openMerchantSettings(m,'مظهر المتجر',name);
  await m.getByText('معاينة رأس المتجر',{exact:true}).waitFor();
  await m.getByRole('button',{name:'بارز',exact:true}).click();
  await m.getByRole('button',{name:'أزرق',exact:true}).click();
  assert.equal(await m.getByLabel('اللون بصيغة HEX').inputValue(),'#2455E6');
  await m.getByText('احفظ المسودة أولًا قبل الإرسال للمراجعة.',{exact:true}).waitFor();
  assert.equal(await m.getByRole('button',{name:'إرسال للمراجعة',exact:true}).isDisabled(),true);
  await m.getByRole('button',{name:'حفظ المسودة',exact:true}).click();
  await m.getByText('حُفظت المسودة.',{exact:true}).waitFor();
  await m.getByRole('button',{name:'إرسال للمراجعة',exact:true}).click();
  await m.getByText('أُرسلت للمراجعة.',{exact:true}).waitFor();
  await o.getByText('محرر المظهر',{exact:true}).first().click();
  await o.getByRole('tab',{name:'متجر محدد',exact:true}).click();
  await o.getByLabel('رقم المتجر').fill(String(store.id));
  await o.getByRole('button',{name:'فتح المظهر',exact:true}).click();
  await o.getByRole('button',{name:'نشر المظهر المراجع',exact:true}).click();
  await o.getByText('تمت العملية.',{exact:true}).waitFor();
  const customer=await browser.newPage();
  if(fixture){await serveFixtureRole(customer,origins.customer,'customer');await coverage.start(customer,'customer',origins.customer);}
  await customer.goto(origins.customer+'/store/'+store.id);
  await customer.getByText(name,{exact:true}).first().waitFor();
  const published=await request(customer,origins.customer,'GET','/stores/'+store.id+'/appearance/public');
  assert.deepEqual(published,{template:'featured',accent:'#2455E6'});
  const header=customer.getByText(name,{exact:true}).first().locator('xpath=../..');
  assert.equal(await header.evaluate(el=>getComputedStyle(el).backgroundColor),'rgb(36, 85, 230)');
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
    await m.getByRole('dialog').getByLabel('اللون بصيغة HEX').fill('#FFFFFF');
    await m.getByRole('dialog').getByText('اختر لوناً بتباين كافٍ مع الأبيض.',{exact:true}).waitFor();
    assert.equal(await m.getByRole('dialog').getByRole('button',{name:'حفظ اللون',exact:true}).isDisabled(),true);
    await m.getByRole('dialog').getByRole('button',{name:'أخضر',exact:true}).click();
    assert.equal(await m.getByRole('dialog').getByLabel('اللون بصيغة HEX').inputValue(),'#176344');
    let release;
    const gate=new Promise(resolve=>{release=resolve});
    await m.route('**/merchant/appearance',async route=>{
     if(route.request().method()==='POST')await gate;
     await route.continue();
    });
    try{
     const started=m.waitForRequest(r=>r.method()==='POST'&&r.url().endsWith('/merchant/appearance'));
     await m.getByRole('dialog').getByRole('button',{name:'حفظ اللون',exact:true}).click();
     await started;
     assert.equal(await m.getByRole('button',{name:'إغلاق مظهر التطبيق',exact:true}).isDisabled(),true);
    }finally{release();}
    await m.getByText('حُفظ مظهر تطبيقك.',{exact:true}).waitFor();
    await m.unroute('**/merchant/appearance');
    assert.equal((await request(m,origins.merchant,'GET','/merchant/appearance')).accent,'#176344');
   }finally{
    const current=await request(m,origins.merchant,'GET','/merchant/appearance');
    if(current.accent!==personal.accent)
     await request(m,origins.merchant,'POST','/merchant/appearance',{revision:current.revision,accent:personal.accent});
   }
  }else await m.getByText('التخصيص الشخصي غير متاح حالياً.',{exact:true}).waitFor();
  await m.getByRole('button',{name:'إغلاق مظهر التطبيق',exact:true}).click();
  await m.getByRole('button',{name:'الحساب',exact:true}).waitFor();
  console.log('PASS Merchant draft, Operator publication and restoration, Customer rendering and account appearance');
  if(globalDefaults){
   // Global publication is exercised only against the disposable database.
   const defaultsPath='/operator/appearance/store-default';
   const publicPath='/stores/'+store.id+'/appearance/public';
   await o.getByRole('tab',{name:'جميع المتاجر',exact:true}).click();
   const panel=o.getByRole('tabpanel',{name:'جميع المتاجر',exact:true});
   const alert=panel.getByRole('alert');
   const publish=panel.getByRole('button',{name:'نشر للجميع',exact:true});
   const save=panel.getByRole('button',{name:'حفظ المسودة',exact:true});
   const accent=panel.getByLabel('اللون بصيغة HEX');
   const initial=await request(o,origins.operator,'GET',defaultsPath);
   assert.equal((await m.request.get(origins.merchant+defaultsPath)).status(),403);
   assert.ok(await publish.isDisabled());
   await accent.fill('#FFFFFF');
   await alert.getByText('اختر لوناً داكناً بتباين كافٍ مع الأبيض.',{exact:true}).waitFor();
   assert.ok(await save.isDisabled());
   const publishColor=async color=>{
    const before=await request(customer,origins.customer,'GET',publicPath);
    await accent.fill(color);
    await save.click();
    await alert.getByText('حُفظت المسودة.',{exact:true}).waitFor();
    assert.deepEqual(await request(customer,origins.customer,'GET',publicPath),before);
    await publish.click();
    await o.getByRole('button',{name:'تأكيد',exact:true}).click();
    await alert.getByText('نُشر مظهر جميع المتاجر.',{exact:true}).waitFor();
    assert.equal((await request(customer,origins.customer,'GET',publicPath)).accent,color);
    return request(o,origins.operator,'GET',defaultsPath);
   };
   const first=await publishColor('#176344');
   assert.notEqual(first.publishedRevision,initial.publishedRevision);
   const second=await publishColor('#633817');
   assert.notEqual(second.publishedRevision,first.publishedRevision);
   await panel.getByRole('combobox',{name:'الإصدار السابق',exact:true}).click();
   await o.getByText('إصدار '+first.publishedRevision,{exact:true}).click();
   await panel.getByRole('button',{name:'استرجاع للجميع',exact:true}).click();
   const restoredResponse=o.waitForResponse(r=>r.request().method()==='POST'&&r.url().endsWith(defaultsPath));
   await o.getByRole('button',{name:'تأكيد',exact:true}).click();
   assert.equal((await restoredResponse).status(),200);
   const restored=await request(o,origins.operator,'GET',defaultsPath);
   assert.notEqual(restored.publishedRevision,second.publishedRevision);
   assert.deepEqual(restored.published,first.published);
   assert.deepEqual(await request(customer,origins.customer,'GET',publicPath),first.published);
   console.log('PASS global Store appearance isolates drafts, publishes and restores the exact version');
  }
 }finally{try{if(fixture)await coverage.finishAll()}finally{await browser.close()}}
}
run().catch(e=>{console.error(e);process.exitCode=1});
