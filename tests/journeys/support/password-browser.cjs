const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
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
   const account=page.getByRole('button',{name:'الحساب',exact:true});
   const passwordToggle=page.getByRole('button',{name:'تغيير كلمة المرور',exact:true});
   const openSecurity=async()=>{
    if(app==='merchant'){
     // The Store chooser header is replaced when automatic selection finishes.
     await page.getByRole('button',{name:'نظرة عامة',exact:true}).waitFor();
     await account.click();
     await page.getByRole('button',{name:'أمان الحساب',exact:true}).click();
    }else if(app==='operator'){
     await page.getByRole('button',{name:'ملف المشغل',exact:true}).click();
     await page.getByRole('button',{name:'أمان الحساب والجلسات',exact:true}).click();
    }else if(app==='captain'){
     await account.click();
    }else{
     await page.getByRole('button',{name:'حسابي',exact:true}).click();
    }
   };
   const logout=async()=>{
    if(app==='operator'){
     await openOperatorSection(page,'اعتماد المتاجر');
     let release,started;
     const intercepted=new Promise(resolve=>{started=resolve});
     const hold=new Promise(resolve=>{release=resolve});
     const queue='**/operator/store-submissions';
     const delay=async route=>{
      const response=await route.fetch();
      assert.equal(response.status(),200);
      started();
      await hold;
      await route.fulfill({response});
     };
     await page.route(queue,delay,{times:1});
     const refresh=page.getByRole('button',{name:'تحديث القائمة',exact:true});
     await refresh.click();
     await intercepted;
     const events=[];
     const relevant=r=>['/me/logout','/stores','/sessions/whoami','/operator/store-submissions'].includes(new URL(r.url()).pathname);
     const request=r=>{if(relevant(r))events.push([new URL(r.url()).pathname,'request'])};
     const response=r=>{if(relevant(r))events.push([new URL(r.url()).pathname,r.status()])};
     const failed=r=>{if(relevant(r))events.push([new URL(r.url()).pathname,'failed'])};
     page.on('request',request);page.on('response',response);page.on('requestfailed',failed);
     // The provider commits logout but its reply is lost. The client must
     // establish revocation by identity readback without replaying the command.
     let logoutWrites=0;
     const logoutCommand=u=>u.origin===url&&u.pathname==='/me/logout';
     const loseLogoutReply=async route=>{
      logoutWrites++;
      const result=await route.fetch({maxRedirects:0});
      assert.ok(result.ok()||(result.status()>=300&&result.status()<400));
      await route.abort();
     };
     await page.route(logoutCommand,loseLogoutReply);
     let releaseProfile,profileStarted;
     const profileRead=new Promise(resolve=>{profileStarted=resolve});
     const holdProfile=new Promise(resolve=>{releaseProfile=resolve});
     const profileRoute=u=>u.origin===url&&u.pathname==='/me';
     const delayProfile=async route=>{
      const result=await route.fetch();
      assert.equal(result.status(),200);
      profileStarted();
      await holdProfile;
      await route.fulfill({response:result});
     };
     await page.route(profileRoute,delayProfile,{times:1});
     try{
      await page.getByRole('button',{name:'ملف المشغل',exact:true}).click();
      await profileRead;
      await page.getByText('جارٍ تحميل الحساب…',{exact:true}).waitFor();
      const logoutButton=page.getByRole('button',{name:'تسجيل الخروج',exact:true});
      await logoutButton.click({trial:true});
      const box=await logoutButton.boundingBox();
      assert.ok(box);
      // Deliver the asynchronous profile read between pointer down and up.
      // The real control must remain under the pointer and execute once.
      await page.mouse.move(box.x+box.width/2,box.y+box.height/2);
      await page.mouse.down();
      releaseProfile();
      try{
       await page.getByText(/حساب المشغل #/).waitFor();
      }finally{await page.mouse.up()}
      await page.getByLabel('البريد الإلكتروني').waitFor();
      assert.equal(logoutWrites,1,'provider logout must not be replayed');
      assert.equal((await page.request.get(url+'/sessions/whoami')).status(),401);
      const late=page.waitForResponse(r=>new URL(r.url()).pathname==='/operator/store-submissions'&&r.status()===200);
      release();
      await (await late).finished();
      await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
      assert.ok(await page.getByLabel('البريد الإلكتروني').isVisible(),'a delayed authorized read cannot restore the Operator after logout');
      assert.equal(await page.getByRole('button',{name:'ملف المشغل',exact:true}).count(),0);
     }catch(error){
      console.error('Operator logout boundary',JSON.stringify(events),
       'retry-warning',await page.getByText('تعذر إنهاء الجلسة حاليًا.',{exact:true}).isVisible(),
       'profile-visible',await page.getByRole('button',{name:'ملف المشغل',exact:true}).isVisible());
      throw error;
     }finally{
      page.off('request',request);page.off('response',response);page.off('requestfailed',failed);
      releaseProfile();release();await page.unroute(profileRoute,delayProfile);
      await page.unroute(queue,delay);await page.unroute(logoutCommand,loseLogoutReply);
     }
     return;
    }
    if(app==='merchant'){
     await page.getByRole('button',{name:'إغلاق',exact:true}).click();
     await account.click();
    }
    await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).click();
   };
   await page.goto(url+(app==='customer'?'/?account=1':''));
   if(app==='merchant'){
    const light=page.getByRole('button',{name:'استخدام المظهر الفاتح',exact:true});
    const dark=page.getByRole('button',{name:'استخدام المظهر الداكن',exact:true});
    await dark.click();
    await light.click();
    const passwordField=page.getByLabel('كلمة المرور',{exact:true});
    assert.equal(await passwordField.evaluate(input=>input.type),'password');
    await page.getByRole('button',{name:'إظهار كلمة المرور',exact:true}).click();
    assert.equal(await passwordField.evaluate(input=>input.type),'text');
    await page.getByRole('button',{name:'إخفاء كلمة المرور',exact:true}).click();
    assert.equal(await passwordField.evaluate(input=>input.type),'password');
   }
   await login(password);
   if(app==='merchant'){
    await account.waitFor();
    assert.equal(await passwordToggle.count(),0,'security controls do not cover the initial Merchant workspace');
   }
   if(app==='operator'){
    await page.getByRole('heading',{name:'الرئيسية',exact:true}).waitFor();
    await openOperatorSection(page,'دعم الطلبات');
    await page.getByRole('heading',{name:'دعم الطلبات',exact:true}).waitFor();
    await openOperatorSection(page,'اعتماد المتاجر');
    await page.getByRole('heading',{name:'اعتماد المتاجر',exact:true}).waitFor();
   }
   if(app==='customer'){
    await page.getByRole('button',{name:'مظهر التطبيق',exact:true}).click();
    const dark=page.getByRole('button',{name:'داكن',exact:true});
    const system=page.getByRole('button',{name:'حسب الجهاز',exact:true});
    await dark.click();
    await page.getByRole('button',{name:'داكن',exact:true,pressed:true}).waitFor();
    await coverage.checkpoint(page);
    await page.reload();
    await page.getByRole('button',{name:'داكن',exact:true,pressed:true}).waitFor();
    await system.click();
    await page.getByRole('button',{name:'حسب الجهاز',exact:true,pressed:true}).waitFor();
    await page.getByRole('button',{name:'العودة إلى إدارة الحساب',exact:true}).click();
    console.log('PASS Customer appearance choice survives reload');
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
    const marketLink=page.getByRole('button',{name:'الرئيسية',exact:true});
    await ordersLink.click();
    await page.waitForURL(u=>u.pathname==='/'&&u.searchParams.get('orders')==='1');
    // The filter is shared by both screens. Wait for the actual destination.
    await page.getByTestId('customer-order-history').waitFor();
    await page.getByRole('button',{name:'قيد التنفيذ',exact:true}).waitFor();
    await page.getByRole('button',{name:'تصفّح المتجر',exact:true}).waitFor({state:'detached'});
    await marketLink.click();
    await page.waitForURL(u=>u.pathname==='/'&&!u.searchParams.has('orders'));
    await ordersLink.waitFor();
    await coverage.finish(page);
    await coverage.start(page,app,url);
    await page.goto(url+'/store/'+storeId);
    await page.getByText('متجر سريع',{exact:true}).first().waitFor();
    await page.getByRole('button',{name:'كل المتاجر',exact:true}).click();
    await openSecurity();
    await passwordToggle.waitFor();
    await page.setViewportSize({width:390,height:844});await checkHeight();
    await page.setViewportSize({width:1280,height:720});
    console.log('PASS Customer viewport and direct Store navigation');
   }
   if(app!=='customer')await openSecurity();
   if(app!=='operator')await passwordToggle.click();
   await page.getByLabel('كلمة المرور الجديدة',{exact:true}).fill(next);
   await page.getByLabel('تأكيد كلمة المرور الجديدة',{exact:true}).fill(`${next}!`);
   await page.getByText('كلمتا المرور غير متطابقتين.',{exact:true}).waitFor();
   assert.equal(await page.getByRole('button',{name:'حفظ كلمة المرور',exact:true}).isDisabled(),true);
   await page.getByLabel('تأكيد كلمة المرور الجديدة',{exact:true}).fill(next);
   await page.getByText('حفظ كلمة المرور',{exact:true}).click();
   await page.getByText('تغيّرت كلمة المرور بنجاح.',{exact:true}).waitFor();
   await logout();
   await page.getByLabel('البريد الإلكتروني').waitFor();
   await login(next);
   await openSecurity();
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
   const current=await (await page.request.get(url+'/sessions/whoami')).json();
   assert.deepEqual(Object.keys(current).sort(),['id','identity']);
   assert.deepEqual(Object.keys(current.identity),['id']);
   let listed;
   await page.route('**/me/sessions?*',async route=>{
    const response=await route.fetch();const pageData=await response.json();listed=pageData.items;
    for(const row of listed)assert.deepEqual(Object.keys(row).sort(),['authenticatedAt','expiresAt','id']);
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
   await page.getByText('لا توجد جلسات أخرى في هذه الصفحة.',{exact:true}).waitFor();
   assert.equal(await page.getByText('إنهاء هذه الجلسة',{exact:true}).count(),0);
   assert.equal((await who(other.session_token)).status,401);
   assert.equal((await page.request.get(url+'/sessions/whoami')).status(),200);
   if(app==='customer'){
    // A response authorized for the old account must not appear after
    // another person signs in on the same browser.
    await otherLogin();
    let release,started,finished;
    const intercepted=new Promise(resolve=>{started=resolve});
    const hold=new Promise(resolve=>{release=resolve});
    const settled=new Promise(resolve=>{finished=resolve});
    const sessionsRoute='**/me/sessions?*';
    const delay=async route=>{
     const response=await route.fetch();
     assert.equal(response.status(),200);
     started();
     await hold;
     try{await route.fulfill({response})}catch{/* Logout may cancel the request. */}
     finally{finished()}
    };
    await page.route(sessionsRoute,delay,{times:1});
    let newStarted,newRelease;
    const newIntercepted=new Promise(resolve=>{newStarted=resolve});
    const newHold=new Promise(resolve=>{newRelease=resolve});
    const delayNew=async route=>{
     const response=await route.fetch();
     assert.equal(response.status(),200);
     newStarted();
     await newHold;
     await route.fulfill({response});
    };
    try{
     await page.getByText('تحديث الجلسات',{exact:true}).click();
     await intercepted;
     await logout();
     await page.getByLabel('البريد الإلكتروني').fill(merchant[0]);
     await page.getByLabel('كلمة المرور',{exact:true}).fill(merchant[1]);
     await page.getByText('دخول',{exact:true}).click();
     await openSecurity();
     await page.route(sessionsRoute,delayNew,{times:1});
     await page.getByText('عرض الجلسات الأخرى',{exact:true}).click();
     await newIntercepted;
     release();
     await settled;
     await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
     assert.equal(await page.getByText('إنهاء هذه الجلسة',{exact:true}).count(),0);
     assert.equal(await page.getByText('تم إنهاء الجلسات الأخرى. بقيت هذه الجلسة مفتوحة.',{exact:true}).count(),0);
     newRelease();
     await page.getByText('جارٍ تحميل الجلسات.',{exact:true}).waitFor({state:'hidden'});
    }finally{release();newRelease();await page.unroute(sessionsRoute,delay);await page.unroute(sessionsRoute,delayNew)}
   }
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
