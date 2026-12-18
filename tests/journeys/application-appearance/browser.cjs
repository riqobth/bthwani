// Synthetic local profile only. Credentials are supplied on stdin.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const {origins,merchant,operator}=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 const request=async(page,origin,method,path,body)=>{
  const response=await page.request.fetch(origin+path,{method,headers:{Origin:origin},...(body?{data:body}:{})});
  assert.equal(response.status(),200,method+' '+path);return response.json();
 };
 const login=async(origin,[email,password])=>{
  const page=await browser.newPage({viewport:{width:1250,height:900}});
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();return page;
 };
 let o,m,original,personal,changed=false,personalChanged=false;
 try{
  o=await login(origins.operator,operator);
  await o.getByText('مظهر التطبيقات',{exact:true}).first().click();
  const statePath='/operator/appearance/apps/customer';
  original=await request(o,origins.operator,'GET',statePath);
  await o.getByLabel('اللون بصيغة HEX').fill('#2455E6');
  await o.getByRole('button',{name:'حفظ المسودة',exact:true}).click();
  await o.getByText('حُفظت المسودة.',{exact:true}).waitFor();
  changed=true;
  await o.getByRole('button',{name:'نشر المسودة',exact:true}).click();
  await o.getByText('نُشر المظهر.',{exact:true}).waitFor();
  const c=await browser.newPage();
  const publicValue=await request(c,origins.customer,'GET','/appearance/apps/customer');
  assert.equal(publicValue.accent,'#2455E6');
  await c.goto(origins.customer);
  await c.waitForFunction(()=>Array.from(document.querySelectorAll('[style]')).some(el=>
   getComputedStyle(el).backgroundColor==='rgb(36, 85, 230)'||getComputedStyle(el).color==='rgb(36, 85, 230)'),{},{timeout:30000});
  m=await login(origins.merchant,merchant);
  await m.getByRole('button',{name:'مظهر تطبيق التاجر',exact:true}).click();
  personal=await request(m,origins.merchant,'GET','/merchant/appearance');
  if(personal.allowed){
   await m.getByLabel('اللون بصيغة HEX').fill('#176344');
   await m.getByRole('button',{name:'حفظ اللون',exact:true}).click();
   await m.getByText('حُفظ مظهر تطبيقك.',{exact:true}).waitFor();personalChanged=true;
   assert.equal((await request(m,origins.merchant,'GET','/merchant/appearance')).accent,'#176344');
  }
  console.log('PASS Operator publication, Customer rendering and Merchant personal appearance');
 }finally{
  try{
   if(personalChanged&&m){
    const current=await request(m,origins.merchant,'GET','/merchant/appearance');
    await request(m,origins.merchant,'POST','/merchant/appearance',{revision:current.revision,accent:personal.accent});
   }
   if(changed&&o&&original){
    const path='/operator/appearance/apps/customer';
    let current=await request(o,origins.operator,'GET',path);
    current=await request(o,origins.operator,'POST',path,{revision:current.revision,command:'save',value:original.published});
    current=await request(o,origins.operator,'POST',path,{revision:current.revision,command:'publish'});
    if(JSON.stringify(original.draft)!==JSON.stringify(original.published))
     await request(o,origins.operator,'POST',path,{revision:current.revision,command:'save',value:original.draft});
   }
  }finally{await browser.close()}
 }
}
run().catch(e=>{console.error(e);process.exitCode=1});
