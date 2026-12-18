const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
(async()=>{
 const [url,kurl,customer,merchant,operator,captain]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  for(const [app,credentials] of [['customer',customer],['merchant',merchant],['operator',operator],['captain',captain]]){
   const [email,password,next]=credentials;
   const page=await browser.newPage();
   const root=path.resolve(process.env.BTHWANI_WORKTREE,'apps',app,'dist');
   await page.route(url+'/**',route=>{
    const p=new URL(route.request().url()).pathname;
    if(p==='/')return route.fulfill({path:path.join(root,'index.html')});
    if(p.startsWith('/_expo/')||p.startsWith('/assets/')){
     const file=path.resolve(root,'.'+p);assert.ok(file.startsWith(root+path.sep));
     return route.fulfill({path:file});
    }
    return route.continue();
   });
   const login=async(pw)=>{
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور',{exact:true}).fill(pw);
    await page.getByText('دخول',{exact:true}).click();
   };
   await page.goto(url);await login(password);
   await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
   if(app==='operator')await page.getByText('أمان الحساب',{exact:true}).click();
   else await page.getByText('تغيير كلمة المرور',{exact:true}).click();
   await page.getByLabel('كلمة المرور الجديدة',{exact:true}).fill(next);
   await page.getByLabel('تأكيد كلمة المرور الجديدة',{exact:true}).fill(next);
   await page.getByText('حفظ كلمة المرور',{exact:true}).click();
   await page.getByText('تغيّرت كلمة المرور بنجاح.',{exact:true}).waitFor();
   await page.getByText('تسجيل الخروج',{exact:true}).click();
   await page.getByLabel('البريد الإلكتروني').waitFor();
   await login(next);
   await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
   const flow=await (await fetch(kurl+'/self-service/login/api')).json();
   const loginResponse=await fetch(kurl+'/self-service/login?flow='+flow.id,{
    method:'POST',headers:{'Content-Type':'application/json',Accept:'application/json'},
    body:JSON.stringify({method:'password',identifier:email,password:next})
   });
   assert.equal(loginResponse.status,200);
   const other=(await loginResponse.json()).session_token;
   const who=()=>fetch(kurl+'/sessions/whoami',{headers:{'X-Session-Token':other}});
   assert.equal((await who()).status,200);
   if(app==='operator')await page.getByText('أمان الحساب',{exact:true}).click();
   await page.getByText('إنهاء الجلسات الأخرى',{exact:true}).click();
   await page.getByText('إلغاء',{exact:true}).click();
   assert.equal((await who()).status,200);
   await page.getByText('إنهاء الجلسات الأخرى',{exact:true}).click();
   await page.getByText('تأكيد إنهاء الجلسات الأخرى',{exact:true}).click();
   await page.getByText('تم إنهاء الجلسات الأخرى. بقيت هذه الجلسة مفتوحة.',{exact:true}).waitFor();
   assert.equal((await who()).status,401);
   await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
   await page.close();
   console.log('PASS browser password change and reauthentication',app);
  }
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
