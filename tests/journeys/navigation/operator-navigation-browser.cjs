const {openOperatorMenu,revealOperatorGroup,openOperatorSection}=require('../_shared/operator-navigation.cjs');
const {navigationGroups}=require('../../../apps/operator/src/ui/navigation-groups.ts');
// Synthetic local Operator. Credentials are supplied on stdin.
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [url,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/operator\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  for(const width of [320,430,1200]){
   const page=await browser.newPage({viewport:{width,height:850},colorScheme:width===320?"dark":"light",
    ...(process.env.BTHWANI_OPERATOR_DIST?{serviceWorkers:'block'}:{})});
   if(process.env.BTHWANI_OPERATOR_DIST){
    const root=path.resolve(process.env.BTHWANI_OPERATOR_DIST);
    await page.route(url+'/**',route=>{
     const pathname=new URL(route.request().url()).pathname;
     if(pathname==='/')return route.fulfill({path:path.join(root,'index.html')});
     if(pathname.startsWith('/assets/')){
      const file=path.resolve(root,'.'+pathname);
      assert.ok(file.startsWith(root+path.sep));
      return route.fulfill({path:file});
     }
     return route.continue();
    });
   }
   await page.goto(url);
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   // Hold the real profile response while the destructive action is available.
   // Its arrival must not move an action under a pointer or touch gesture.
   let release,started;
   const held=new Promise(resolve=>{release=resolve});
   const intercepted=new Promise(resolve=>{started=resolve});
   const profileRoute=u=>u.origin===url&&u.pathname==='/me';
   const delayProfile=async route=>{
    const response=await route.fetch();
    assert.equal(response.status(),200);
    started();
    await held;
    await route.fulfill({response});
   };
   await page.route(profileRoute,delayProfile,{times:1});
   const logout=page.getByRole('button',{name:'تسجيل الخروج',exact:true});
   try{
    await page.getByRole('button',{name:'ملف المشغل',exact:true}).click();
    await intercepted;
    await page.getByText('جارٍ تحميل الحساب…',{exact:true}).waitFor();
    await logout.click({trial:true});
    const before=await logout.boundingBox();
    release();
    await page.getByText(/حساب المشغل #/).waitFor();
    await logout.click({trial:true});
    const after=await logout.boundingBox();
    assert.ok(before&&after&&Math.abs(before.x-after.x)<=1&&Math.abs(before.y-after.y)<=1,
     width+'px profile read moved logout: '+JSON.stringify({before,after}));
   }finally{release();await page.unroute(profileRoute,delayProfile)}
   // Error and retry use the same stable slot as loading and success.
   await page.getByRole('button',{name:'ملف المشغل',exact:true}).click();
   await logout.waitFor({state:'hidden'});
   await page.route(profileRoute,r=>r.fulfill({status:503,json:{}}),{times:1});
   await page.getByRole('button',{name:'ملف المشغل',exact:true}).click();
   await page.getByText('تعذر تحميل بيانات الحساب',{exact:true}).waitFor();
   await logout.click({trial:true});
   const errorBox=await logout.boundingBox();
   await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
   await page.getByText(/حساب المشغل #/).waitFor();
   await logout.click({trial:true});
   const retryBox=await logout.boundingBox();
   assert.ok(errorBox&&retryBox&&Math.abs(errorBox.x-retryBox.x)<=1&&Math.abs(errorBox.y-retryBox.y)<=1,
    width+'px profile retry moved logout: '+JSON.stringify({errorBox,retryBox}));
   const popup=await page.locator('.ant-popover:visible').boundingBox();
   assert.ok(popup&&popup.x>=-1&&popup.x+popup.width<=width+1,
    width+'px profile disclosure must fit the viewport: '+JSON.stringify(popup));
   assert.equal(await page.evaluate(()=>window.scrollX),0,'profile actions must not horizontally scroll the workspace');

   await page.getByRole('radio',{name:'داكن',exact:true}).check();
   await page.waitForFunction(()=>document.documentElement.style.colorScheme==='dark');
   await page.getByRole('radio',{name:'فاتح',exact:true}).check();
   await page.waitForFunction(()=>document.documentElement.style.colorScheme==='light');
   await page.reload();
   await page.waitForFunction(()=>document.documentElement.style.colorScheme==='light');
   await page.getByRole('button',{name:'ملف المشغل',exact:true}).click();
   await page.getByRole('radio',{name:'حسب النظام',exact:true}).check();
   await page.getByRole('button',{name:'ملف المشغل',exact:true}).click();
   const action=page.getByRole('button',{name:'عرض تفاصيل طلبات بانتظار التسوية',exact:true});
   await action.waitFor();
   const supportButton=page.getByRole('button',{name:'حالات الدعم',exact:true});
   const supportBox=await supportButton.boundingBox();
   assert.ok(supportBox&&supportBox.width>=44&&supportBox.height>=44,
    width+'px Operator support header button must be at least 44x44 CSS pixels: '+JSON.stringify(supportBox));
   if(width<992){
    const menuBox=await page.getByRole('button',{name:'فتح القائمة',exact:true}).boundingBox();
    assert.ok(menuBox&&menuBox.width>=44&&menuBox.height>=44,
     width+'px Operator menu header button must be at least 44x44 CSS pixels: '+JSON.stringify(menuBox));
   }
   if(width<=430){
    const columns=await page.locator('.operator-metrics').evaluate(el=>getComputedStyle(el).gridTemplateColumns.trim().split(/\s+/));
    assert.equal(columns.length,2,'Operator metrics must keep two compact columns');
   }
   const box=await action.boundingBox();
   assert.ok(box&&box.height>=44&&box.x>=-1&&box.x+box.width<=width+1,
    width+'px Operator metric action must be inside the card and at least 44 CSS pixels tall: '+JSON.stringify(box));
   await action.focus();
   await page.keyboard.press('Enter');
   await page.getByRole('heading',{name:'دفتر الأستاذ',exact:true}).waitFor();
   const menu=await openOperatorMenu(page);
   if(width===1200&&process.env.BTHWANI_NAV_SCREENSHOT)await page.screenshot({path:process.env.BTHWANI_NAV_SCREENSHOT});
   // Each real section must be accessible through its one owning group.
   for(const group of navigationGroups){
    await revealOperatorGroup(menu,group);
    for(const [,name] of group.items){
     const visibleName=group.items.length===1&&group.key!=='workspace'?group.label:name;
     await menu.getByRole('menuitem',{name:visibleName,exact:true}).waitFor();
    }
   }
   await openOperatorSection(page,'دفتر الأستاذ');
   await page.getByRole('heading',{name:'دفتر الأستاذ',exact:true}).waitFor();
   const selected=await openOperatorMenu(page);
   assert.match(await selected.getByRole('menuitem',{name:'دفتر الأستاذ',exact:true}).getAttribute('class'),/selected/);
   if(width===1200){
    assert.equal(await page.evaluate(()=>window.location.hash),'#/ledger');
    await page.reload();
    await page.getByRole('heading',{name:'دفتر الأستاذ',exact:true}).waitFor();
    await openOperatorSection(page,'اعتماد المتاجر');
    await page.getByRole('heading',{name:'اعتماد المتاجر',exact:true}).waitFor();
    assert.equal(await page.evaluate(()=>window.location.hash),'#/stores');
    await page.getByLabel('البحث في قائمة مراجعة المتاجر',{exact:true}).fill('لا يوجد متجر 987654321');
    await page.getByText('لا توجد متاجر مطابقة للبحث.',{exact:true}).waitFor();
    await page.getByRole('button',{name:'تحديث القائمة',exact:true}).waitFor();
    await page.goBack();
    await page.getByRole('heading',{name:'دفتر الأستاذ',exact:true}).waitFor();
    if(process.env.BTHWANI_OPERATOR_DIST)
     await page.route('**/assets/PoliciesPanel-*.js',route=>route.abort(),{times:1});
    await openOperatorSection(page,'السياسات');
    if(process.env.BTHWANI_OPERATOR_DIST){
     await page.getByText('تعذر فتح مساحة العمل',{exact:true}).waitFor();
     await page.getByRole('button',{name:'إعادة تحميل الصفحة',exact:true}).click();
    }
    await page.getByRole('heading',{name:'السياسات',exact:true}).waitFor();
    assert.equal(await page.evaluate(()=>window.location.hash),'#/policies');
    await page.getByText('العمولات والاتفاقيات',{exact:true}).waitFor();
    await page.getByText('تخصيص تطبيق التاجر',{exact:true}).waitFor();
    await page.getByText('إعدادات المالية التجريبية',{exact:true}).waitFor();
    await page.route('**/operator/commissions',route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
    await page.getByRole('button',{name:'تحديث السياسات',exact:true}).click();
    await page.getByText('تعذر تحميل القيمة الحالية. حدّث القائمة للمحاولة مجددًا.',{exact:true}).waitFor();
    await page.getByText('التخصيص مسموح',{exact:true}).or(page.getByText('التخصيص موقوف',{exact:true})).waitFor();
    await page.getByRole('button',{name:'تحديث السياسات',exact:true}).click();
    await page.getByText('إعدادات المالية التجريبية',{exact:true}).waitFor();
    await page.getByRole('button',{name:'إدارة تخصيص التاجر',exact:true}).click();
    assert.equal(await page.evaluate(()=>window.location.hash),'#/appearance/merchant');
    await page.getByLabel('التطبيق',{exact:true}).waitFor();
    assert.match(await page.locator('#appearance-app-select').evaluate(el=>el.parentElement.parentElement.innerText),/تطبيق التاجر/);
    const permission=page.getByRole('switch',{name:'السماح للتاجر بتخصيص تطبيقه'});
    await permission.waitFor();
    const initiallyAllowed=await permission.getAttribute('aria-checked')==='true';
    const comparison=page.getByText('المسودة الحالية',{exact:true}).locator('..');
    await comparison.getByText(initiallyAllowed?'التخصيص مسموح':'التخصيص موقوف',{exact:true}).waitFor();
    let policyWrites=0;
    const watchPolicyWrite=request=>{if(request.method()==='POST'&&new URL(request.url()).pathname==='/operator/appearance/apps/merchant')policyWrites++};
    page.on('request',watchPolicyWrite);
    await permission.click();
    await comparison.getByText(initiallyAllowed?'التخصيص موقوف':'التخصيص مسموح',{exact:true}).waitFor();
    await permission.click();
    await comparison.getByText(initiallyAllowed?'التخصيص مسموح':'التخصيص موقوف',{exact:true}).waitFor();
    page.off('request',watchPolicyWrite);
    assert.equal(policyWrites,0);
    await openOperatorSection(page,'السياسات');
    await page.getByRole('button',{name:'فتح إدارة العمولات',exact:true}).click();
    await page.getByRole('heading',{name:'دفتر الأستاذ',exact:true}).waitFor();
    assert.equal(await page.evaluate(()=>window.location.hash),'#/ledger');
    await page.goto(url+'/#/stores/1');
    await page.getByRole('heading',{name:'اعتماد المتاجر',exact:true}).waitFor();
    await page.getByText('تصفية على طلب المتجر رقم #1',{exact:true}).waitFor();
    await page.getByRole('button',{name:'عرض جميع الطلبات',exact:true}).click();
    assert.equal(await page.evaluate(()=>window.location.hash),'#/stores');
    await openOperatorSection(page,'التحليلات');
    await page.getByRole('heading',{name:'التحليلات',exact:true}).waitFor();
    assert.equal(await page.evaluate(()=>window.location.hash),'#/analytics');
    await page.getByText('ملخص المنصة المباشر',{exact:true}).waitFor();
    await page.getByText('حركة الطلبات خلال الفترة',{exact:true}).waitFor();
    await page.getByText('المبيعات المكتملة حسب العملة',{exact:true}).waitFor();
    await page.getByText('أعلى المتاجر نشاطًا',{exact:true}).waitFor();
    await page.getByText('آخر 30 يومًا',{exact:true}).click();
    await page.getByRole('button',{name:'تحديث التحليلات',exact:true}).waitFor();
    await openOperatorSection(page,'العروض والكوبونات');
    await page.getByRole('heading',{name:'العروض والكوبونات',exact:true}).waitFor();
    assert.equal(await page.evaluate(()=>window.location.hash),'#/promotions');
    await page.getByText('كوبونات المتاجر المفعّلة بتمويل التاجر',{exact:true}).waitFor();
    await openOperatorSection(page,'الأسطول والمركبات');
    await page.getByRole('heading',{name:'الأسطول والمركبات',exact:true}).waitFor();
    assert.equal(await page.evaluate(()=>window.location.hash),'#/fleet');
    await page.getByText('الأسطول ومركبات الكباتن',{exact:true}).waitFor();
    await openOperatorSection(page,'الطرود واللوجستيات');
    await page.getByRole('heading',{name:'الطرود واللوجستيات',exact:true}).waitFor();
    assert.equal(await page.evaluate(()=>window.location.hash),'#/logistics');
    await page.getByText('طلبات توصيل الطرود المستقلة',{exact:true}).waitFor();
    await openOperatorSection(page,'نقل الركاب');
    await page.getByRole('heading',{name:'نقل الركاب',exact:true}).waitFor();
    assert.equal(await page.evaluate(()=>window.location.hash),'#/mobility');
    await page.getByText('رحلات نقل الركاب المستقلة',{exact:true}).waitFor();
   }
   await page.close();
  }
  console.log('Operator grouped navigation passed at narrow and wide widths');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
