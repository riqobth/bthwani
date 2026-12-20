const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
// Synthetic local profile only. Credentials are supplied on stdin.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
async function run(){
 const input=JSON.parse(readFileSync(0,'utf8'));
 const fixture=process.argv[2]==='--fixture';
 const [url,merchantCreds,operatorCreds]=fixture?input:[];
 const {origins,merchant,operator,captain}=fixture?{origins:{operator:url,merchant:url,customer:url},merchant:merchantCreds,operator:operatorCreds}:input;
 const coverage=new BrowserCoverage();
 const browser=await launchBrowser();
 const request=async(page,origin,method,path,body)=>{
  const response=await page.request.fetch(origin+path,{method,headers:{Origin:origin},...(body?{data:body}:{})});
  assert.equal(response.status(),200,method+' '+path);return response.json();
 };
 const openPage=async(role,origin)=>{
  const page=await browser.newPage({viewport:{width:1250,height:900}});
  if(fixture){await serveFixtureRole(page,origin,role);await coverage.start(page,role,origin);}
  return page;
 };
 const login=async(role,origin,[email,password])=>{
  const page=await openPage(role,origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();return page;
 };
 let o,m,original,personal,originalCaptain,captainChanged=false,changed=false,personalChanged=false;
 let failure;
 const restorationErrors=[];
 try{
  o=await login('operator',origins.operator,operator);
  await openOperatorSection(o,'محرر المظهر');
  const panel=o.getByRole('region',{name:'التطبيقات',exact:true});
  const statePath='/operator/appearance/apps/customer';
  original=await request(o,origins.operator,'GET',statePath);
  await panel.getByRole('button',{name:'فتح لوحة الألوان'}).click();
  await o.getByText('ألوان مقترحة',{exact:true}).waitFor();
  await panel.getByRole('button',{name:'فتح لوحة الألوان'}).click();
  await o.getByText('ألوان مقترحة',{exact:true}).waitFor({state:'hidden'});
  await panel.getByRole('button',{name:'نص تجريبي · Cairo',exact:true}).click();
  await panel.getByRole('button',{name:'أخضر',exact:true}).click();
  assert.equal(await panel.getByLabel('اللون بصيغة HEX').inputValue(),'#176344');
  await panel.getByText('احفظ المسودة أولًا قبل النشر.',{exact:true}).waitFor();
  assert.equal(await panel.getByRole('button',{name:'نشر المسودة',exact:true}).isDisabled(),true);
  await panel.getByLabel('اللون بصيغة HEX').fill('#2455E6');
  await panel.getByRole('button',{name:'حفظ المسودة',exact:true}).click();
  await o.getByText('حُفظت المسودة.',{exact:true}).waitFor();
  changed=true;
  await panel.getByRole('button',{name:'نشر المسودة',exact:true}).click();
  await o.getByText('نُشر المظهر.',{exact:true}).waitFor();
  const afterPublish=await request(o,origins.operator,'GET',statePath);
  assert.equal(afterPublish.published.font,'cairo');
  if(afterPublish.history.length){
   const prior=afterPublish.history[0];
   await panel.getByRole('combobox',{name:'الإصدار السابق',exact:true}).click();
   await o.getByText('إصدار '+prior,{exact:true}).click();
   await panel.getByRole('button',{name:'استرجاع الإصدار',exact:true}).click();
   await o.getByText('اُستعيد المظهر.',{exact:true}).waitFor();
   assert.equal(await panel.getByRole('button',{name:'استرجاع الإصدار',exact:true}).isDisabled(),true);
   await panel.getByLabel('اللون بصيغة HEX').fill('#2455E6');
   await panel.getByRole('button',{name:'حفظ المسودة',exact:true}).click();
   await o.getByText('حُفظت المسودة.',{exact:true}).waitFor();
   await panel.getByRole('button',{name:'نشر المسودة',exact:true}).click();
   await o.getByText('نُشر المظهر.',{exact:true}).waitFor();
  }
  const oAuth=await login('operator',origins.operator,operator);
  await openOperatorSection(oAuth,'محرر المظهر');
  const authPanel=oAuth.getByRole('region',{name:'التطبيقات',exact:true});
  await authPanel.getByLabel('اللون بصيغة HEX').waitFor();
  await oAuth.route('**/operator/appearance/apps/captain',route=>route.fulfill({status:401,contentType:'application/json',body:'{}'}));
  await authPanel.getByRole('combobox',{name:'التطبيق',exact:true}).click();
  await oAuth.getByText('تطبيق الكابتن',{exact:true}).click();
  await oAuth.getByRole('button',{name:'دخول',exact:true}).waitFor();
  if(fixture)await coverage.finish(oAuth);
  await oAuth.close();
  const c=await openPage('customer',origins.customer);
  const publicValue=await request(c,origins.customer,'GET','/appearance/apps/customer');
  assert.equal(publicValue.accent,'#2455E6');
  await c.goto(origins.customer);
  await c.waitForFunction(()=>Array.from(document.querySelectorAll('[style]')).some(el=>
   getComputedStyle(el).fontFamily.includes('Cairo')),null,{timeout:30000});
  await c.waitForFunction(()=>Array.from(document.querySelectorAll('[style]')).some(el=>
   getComputedStyle(el).backgroundColor==='rgb(36, 85, 230)'||getComputedStyle(el).color==='rgb(36, 85, 230)'),{},{timeout:30000});
  m=await login('merchant',origins.merchant,merchant);
  if(fixture)await m.getByRole('button',{name:'نظرة عامة',exact:true}).waitFor();
  await m.getByRole('button',{name:'الحساب',exact:true}).click();
  await m.getByRole('button',{name:'مظهر تطبيق التاجر',exact:true}).click();
  personal=await request(m,origins.merchant,'GET','/merchant/appearance');
  if(personal.allowed){
   await m.getByLabel('اللون بصيغة HEX').fill('#176344');
   await m.getByRole('button',{name:'حفظ اللون',exact:true}).click();
   await m.getByText('حُفظ مظهر تطبيقك.',{exact:true}).waitFor();personalChanged=true;
   assert.equal((await request(m,origins.merchant,'GET','/merchant/appearance')).accent,'#176344');
  }
  if(captain&&origins.captain){
   const path='/operator/appearance/apps/captain';
   originalCaptain=await request(o,origins.operator,'GET',path);
   const state=await request(o,origins.operator,'POST',path,{revision:originalCaptain.revision,
    command:'save',value:{accent:'#2455E6',personalAllowed:false}});
   captainChanged=true;
   await request(o,origins.operator,'POST',path,{revision:state.revision,command:'publish'});
   const page=await login('captain',origins.captain,captain);
   await page.waitForFunction(()=>Array.from(document.querySelectorAll('[style]')).some(el=>
    getComputedStyle(el).backgroundColor==='rgb(36, 85, 230)'||getComputedStyle(el).color==='rgb(36, 85, 230)'),{},{timeout:30000});
   await page.getByText('مركز المهمة',{exact:true}).first().waitFor();
  }
  console.log('PASS Operator publication, Customer rendering and Merchant personal appearance'+(captain?' and Captain rendering':''));
 }catch(error){failure=error}finally{
  try{
   const restores=await Promise.allSettled([
   (async()=>{if(captainChanged&&o&&originalCaptain){
    const path='/operator/appearance/apps/captain';
    let current=await request(o,origins.operator,'GET',path);
    current=await request(o,origins.operator,'POST',path,{revision:current.revision,command:'save',value:originalCaptain.published});
    current=await request(o,origins.operator,'POST',path,{revision:current.revision,command:'publish'});
    if(JSON.stringify(originalCaptain.draft)!==JSON.stringify(originalCaptain.published))
     await request(o,origins.operator,'POST',path,{revision:current.revision,command:'save',value:originalCaptain.draft});
   }})(),
   (async()=>{if(personalChanged&&m){
    const current=await request(m,origins.merchant,'GET','/merchant/appearance');
    await request(m,origins.merchant,'POST','/merchant/appearance',{revision:current.revision,accent:personal.accent});
   }})(),
   (async()=>{if(changed&&o&&original){
    const path='/operator/appearance/apps/customer';
    let current=await request(o,origins.operator,'GET',path);
    current=await request(o,origins.operator,'POST',path,{revision:current.revision,command:'save',value:original.published});
    current=await request(o,origins.operator,'POST',path,{revision:current.revision,command:'publish'});
    if(JSON.stringify(original.draft)!==JSON.stringify(original.published))
     await request(o,origins.operator,'POST',path,{revision:current.revision,command:'save',value:original.draft});
   }})(),
   ]);
   restorationErrors.push(...restores.filter(r=>r.status==='rejected').map(r=>r.reason));
  }finally{try{if(fixture)await coverage.finishAll()}finally{await browser.close()}}
 }
 if(restorationErrors.length)throw new AggregateError([...(failure?[failure]:[]),...restorationErrors],'Appearance restoration failed');
 if(failure)throw failure;
}
run().catch(e=>{console.error(e);process.exitCode=1});
