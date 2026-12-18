const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
(async()=>{
 const [url,kurl,storeId,customer,merchant,operator,captain]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const coverage=new BrowserCoverage();
 const browser=await launchBrowser();
 try{
  for(const [app,credentials] of [['customer',customer],['merchant',merchant],['operator',operator],['captain',captain]]){
   const [email,password,next]=credentials;
   const page=await browser.newPage();
   await serveFixtureRole(page,url,app);
   const login=async(pw)=>{
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور',{exact:true}).fill(pw);
    await page.getByText('دخول',{exact:true}).click();
   };
   await coverage.start(page,app,url);
   await page.goto(url);await login(password);
   await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
   if(app==='merchant'){
    const stores=page.getByText('متاجري',{exact:true});
    const security=page.getByText('تغيير كلمة المرور',{exact:true});
    await stores.waitFor();await security.waitFor();
    assert.ok(await stores.evaluate((el,other)=>!!(el.compareDocumentPosition(other)&Node.DOCUMENT_POSITION_FOLLOWING),await security.elementHandle()));
   }
   if(app==='operator'){
    await page.getByRole('heading',{name:'مراجعة المتاجر'}).waitFor();
    await page.getByRole('tab',{name:'دعم الطلبات'}).click();
    await page.getByRole('heading',{name:'دعم الطلبات'}).waitFor();
    await page.getByRole('tab',{name:'مراجعة المتاجر'}).click();
   }
   if(app==='customer'){
    const checkHeight=async()=>{
     const height=await page.getByText('تغيير كلمة المرور',{exact:true}).evaluate(el=>{
      for(let p=el.parentElement;p;p=p.parentElement){
       if(['auto','scroll'].includes(getComputedStyle(p).overflowY))return p.getBoundingClientRect().height;
      }
      return document.documentElement.clientHeight;
     });
     assert.ok(height>0.85*(await page.evaluate(()=>window.innerHeight)),'workspace uses available viewport');
    };
    await checkHeight();
    const ordersLink=page.getByRole('button',{name:'طلباتي',exact:true});
    const marketLink=page.getByRole('button',{name:'العودة إلى المتاجر',exact:true});
    await ordersLink.click();
    await page.waitForURL(u=>u.pathname==='/'&&u.searchParams.get('orders')==='1');
    // The filter is shared by both screens. Wait for the actual destination.
    await marketLink.waitFor();
    await page.getByRole('button',{name:'قيد التنفيذ',exact:true}).waitFor();
    await page.getByRole('button',{name:'تصفّح المتجر',exact:true}).waitFor({state:'detached'});
    await marketLink.click();
    await page.waitForURL(u=>u.pathname==='/'&&!u.searchParams.has('orders'));
    await ordersLink.waitFor();
    await coverage.finish(page);
    await coverage.start(page,app,url);
    await page.goto(url+'/store/'+storeId);
    await page.getByText('متجر سريع',{exact:true}).first().waitFor();
    await page.getByText('كل المتاجر',{exact:true}).click();
    await page.getByText('تغيير كلمة المرور',{exact:true}).waitFor();
    await page.setViewportSize({width:390,height:844});await checkHeight();
    await page.setViewportSize({width:1280,height:720});
    console.log('PASS Customer viewport and direct Store navigation');
   }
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
   const otherLogin=async()=>{
    const flow=await (await fetch(kurl+'/self-service/login/api')).json();
    const response=await fetch(kurl+'/self-service/login?flow='+flow.id,{
     method:'POST',headers:{'Content-Type':'application/json',Accept:'application/json'},
     body:JSON.stringify({method:'password',identifier:email,password:next})
    });
    assert.equal(response.status,200);
    return await response.json();
   }
   const target=await otherLogin(), other=await otherLogin();
   const who=token=>fetch(kurl+'/sessions/whoami',{headers:{'X-Session-Token':token}});
   assert.equal((await who(target.session_token)).status,200);
   if(app==='operator')await page.getByText('أمان الحساب',{exact:true}).click();
   const current=await (await page.request.get(url+'/sessions/whoami')).json();
   assert.deepEqual(Object.keys(current).sort(),['id','identity']);
   assert.deepEqual(Object.keys(current.identity),['id']);
   let listed;
   await page.route('**/sessions?*',async route=>{
    const response=await route.fetch();listed=await response.json();
    for(const row of listed){assert.deepEqual(Object.keys(row).sort(),['authenticated_at','expires_at','id','identity']);assert.deepEqual(Object.keys(row.identity),['id'])}
    return route.fulfill({response});
   });
   await page.getByText('عرض الجلسات الأخرى',{exact:true}).click();
   await page.getByText('إنهاء هذه الجلسة',{exact:true}).first().waitFor();
   if(process.env.BTHWANI_SESSION_SCREENSHOT_DIR&&['customer','operator'].includes(app))
    await page.screenshot({path:path.join(process.env.BTHWANI_SESSION_SCREENSHOT_DIR,app+'-sessions.png'),fullPage:true});
   const index=listed.filter(row=>row.id!==current.id).findIndex(row=>row.id===target.session.id);
   assert.ok(index>=0);
   await page.getByText('إنهاء هذه الجلسة',{exact:true}).nth(index).click();
   await page.getByText('إلغاء',{exact:true}).click();
   assert.equal((await who(target.session_token)).status,200);
   await page.getByText('إنهاء هذه الجلسة',{exact:true}).nth(index).click();
   await page.getByText('تأكيد إنهاء الجلسة',{exact:true}).click();
   await page.getByText('تم إنهاء الجلسة المحددة.',{exact:true}).waitFor();
   assert.equal((await who(target.session_token)).status,401);
   assert.equal((await who(other.session_token)).status,200);
   await page.getByText('إنهاء الجلسات الأخرى',{exact:true}).click();
   await page.getByText('إلغاء',{exact:true}).click();
   assert.equal((await who(other.session_token)).status,200);
   await page.getByText('إنهاء الجلسات الأخرى',{exact:true}).click();
   await page.getByText('تأكيد إنهاء الجلسات الأخرى',{exact:true}).click();
   await page.getByText('تم إنهاء الجلسات الأخرى. بقيت هذه الجلسة مفتوحة.',{exact:true}).waitFor();
   assert.equal((await who(other.session_token)).status,401);
   assert.equal((await page.request.get(url+'/sessions/whoami')).status(),200);
   await coverage.finish(page);
   await page.close();
   console.log('PASS browser password change and reauthentication',app);
  }
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
})().catch(e=>{
 const frames=String(e.stack??'').split('\n').filter(line=>line.includes('password-browser.cjs:'));
 console.error('Account security browser check failed',frames.join('\n'));
 process.exitCode=1;
});
