const {openOperatorSection,operatorLogout}=require('../_shared/operator-navigation.cjs');
const {verifyBrandFont}=require('../_shared/verify-brand-font.cjs');
const { BrowserCoverage } = require('../_shared/browser-coverage.cjs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { readFileSync } = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

async function verify() {
 const [url, operatorCreds, nonOperatorCreds, customerPersonId, returnStoreName, publishStoreName, candidatePersonId, pubStoreId, directStoreName] = JSON.parse(readFileSync(0, 'utf8'));
 assert.match(url, /^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const root = path.resolve(process.env.BTHWANI_WORKTREE, 'apps', 'operator', 'dist');
 const coverage = new BrowserCoverage();
 const browser = await launchBrowser();
 const {themes}=await import('../../../packages/design-tokens/src/index.ts');
 const rgb=hex=>'rgb('+hex.slice(1).match(/../g).map(x=>parseInt(x,16)).join(', ')+')';
 try {
  const openOperatorApp = async ([email, password]) => {
   const page = await browser.newPage({ viewport: { width: 1280, height: 800 } });
   await page.route(url + '/**', (route) => {
    const pathname = new URL(route.request().url()).pathname;
    if (pathname === '/') return route.fulfill({ path: path.join(root, 'index.html') });
    if (pathname.startsWith('/assets/')) {
     const file = path.resolve(root, '.' + pathname);
     assert.ok(file.startsWith(root + path.sep));
     return route.fulfill({ path: file });
    }
    return route.continue();
   });
   await coverage.start(page, 'operator', url);
   await page.goto(url);
   assert.equal(await page.evaluate(() => document.documentElement.dir), 'rtl');
   await verifyBrandFont(page,"operator");
   const signIn=page.getByRole('button',{name:'دخول',exact:true});
   await signIn.waitFor();
   for(const mode of ['dark','light']){
    await page.emulateMedia({colorScheme:mode,reducedMotion:'reduce'});
    await page.waitForFunction(({fill,text,mode})=>{
     const button=[...document.querySelectorAll('button')].find(e=>e.textContent.trim()==='دخول');
     return document.documentElement.style.colorScheme===mode&&button&&getComputedStyle(button).backgroundColor===fill&&getComputedStyle(button).color===text;
    },{fill:rgb(themes[mode].action),text:rgb(themes[mode].onAction),mode});
   }
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByRole('button', { name: 'دخول' }).click();
   return page;
  };

  if(process.argv[2]==='--analytics-freshness'){
   const page=await openOperatorApp(operatorCreds);
   await openOperatorSection(page,'التحليلات');
   await page.getByText('المتاجر المنشورة',{exact:true}).waitFor();
   const receivedAt=page.getByTestId('analytics-received-at');
   await receivedAt.locator('time').waitFor();
   const summary=url=>url.pathname==='/operator/analytics/summary'&&url.searchParams.get('days')==='7';
   await page.route(summary,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
   const failed=page.waitForResponse(r=>summary(new URL(r.url()))&&r.status()===503);
   await page.getByRole('button',{name:'تحديث التحليلات',exact:true}).click();
   await failed;
   await page.getByText('تعذر تحميل تحليلات المنصة حاليًا.',{exact:true}).waitFor();
   assert.equal(await receivedAt.count(),0,'A failed analytics read must clear its receipt time');
   await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
   await receivedAt.locator('time').waitFor();
   await coverage.finish(page);
   await page.close();
   console.log('PASS Operator analytics receipt time clears on failure and returns after retry');
   return;
  }

  if(process.argv[2]==='--arrival-escalation'){
   const page=await openOperatorApp(operatorCreds);
   await openOperatorSection(page,'متابعة التوصيل');
   await page.getByText('تصعيدات وصول الكابتن',{exact:true}).waitFor({timeout:20000});
   const action=page.getByRole('button',{name:new RegExp('^متابعة الطلب #'+customerPersonId+'$')});
   await action.waitFor({timeout:20000});await action.click();
   await page.getByPlaceholder('رسالة للعميل عبر الدعم').waitFor();
   await coverage.finish(page);
   console.log('PASS Operations sees the overdue arrival and platform contact action');
   return;
  }
  if(process.argv[2]==='--analytics-refresh'){
   const page=await openOperatorApp(operatorCreds);
   await openOperatorSection(page,'التحليلات');
   await page.getByText('المتاجر المنشورة',{exact:true}).waitFor();
   const refresh=page.getByRole('button',{name:'تحديث التحليلات',exact:true});
   const summary=url=>url.pathname==='/operator/analytics/summary'&&url.searchParams.get('days')==='7';
   const success=page.waitForResponse(r=>summary(new URL(r.url()))&&r.status()===200);
   await refresh.click();
   const {from,until,platform}=await (await success).json();
   const period=until;
   const windowAt=value=>page.getByTestId('analytics-window').locator('time[datetime=\"'+value+'\"]');
   await windowAt(period).waitFor();
   await page.getByTestId('platform-snapshot-time').locator('time[datetime="'+period+'"]').waitFor();
   const receivedAt=page.getByTestId('analytics-received-at');
   await receivedAt.locator('time').waitFor();
   for(const [count,action] of [
    [platform.unsettledOrders,'مراجعة التسويات'],
    [platform.pendingStores,'مراجعة المتاجر'],
    [platform.openSupportCases,'مراجعة حالات الدعم'],
   ]){
    assert.equal(await page.getByRole('button',{name:action,exact:true}).count(),count>0?1:0);
   }
   assert.equal(await page.getByTestId('analytics-window').locator('time').count(),2);
   await page.getByText(/نسبة المكتمل من الطلبات المنشأة/).waitFor();
   await page.getByText(/بما فيها الطلبات الجارية والملغاة والمرفوضة/).waitFor();
   await page.route(summary,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
   await refresh.click();
   await page.getByText('تعذر تحميل تحليلات المنصة حاليًا.',{exact:true}).waitFor();
   assert.equal(await windowAt(period).count(),0);
   assert.equal(await receivedAt.count(),0);
   assert.equal(await page.getByText('المتاجر المنشورة',{exact:true}).count(),0);
   await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
   await page.getByText('المتاجر المنشورة',{exact:true}).waitFor();
   await receivedAt.locator('time').waitFor();
   await openOperatorSection(page,'السياسات');
   const financeRead=page.waitForResponse(r=>new URL(r.url()).pathname==='/operator/commission-policies'&&r.status()===200);
   await page.getByRole('button',{name:'تحديث السياسات',exact:true}).click();
   const commissions=await (await financeRead).json();
   await page.getByText('إعدادات المالية التجريبية',{exact:true}).waitFor();
   assert.equal(await page.getByText('بيانات تجريبية',{exact:true}).count(),0);
   assert.ok(commissions.length>0,'fixture must include a configured commission');
   const commission=commissions.find(row=>row.canManage);
   assert.ok(commission,'fixture must include an authorized commission publisher');
   await page.getByLabel('متجر العمولة').click();
   await page.getByText(`${commission.storeName} · #${commission.storeId}`,{exact:true}).click();
   await page.getByText(`العمولة الحالية · ${(commission.commissionBps/100).toFixed(2)}%`,{exact:true}).waitFor();
   const commissionRoute=url=>url.pathname==='/operator/commission-policies';
   await page.route(commissionRoute,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
   await page.getByRole('button',{name:'تحديث السياسات',exact:true}).click();
   await page.getByText('تعذّر تحميل سياسة العمولة أو الطلبات المحفوظة. أعد التحقق قبل المتابعة.',{exact:true}).waitFor();
   assert.equal(await page.getByText(/العمولة الحالية ·/).count(),0);
   await page.getByRole('button',{name:'تحديث السياسات',exact:true}).click();
   await page.getByText(`العمولة الحالية · ${(commission.commissionBps/100).toFixed(2)}%`,{exact:true}).waitFor();
   await page.getByRole('button',{name:'إدارة تخصيص التاجر',exact:true}).click();
   const accent=page.getByLabel('اللون بصيغة HEX');
   await accent.waitFor();await accent.fill('#2455E6');
   let saveCalls=0;
   await page.route(url=>url.pathname==='/operator/appearance/apps/merchant',async route=>{
    if(route.request().method()!=='POST')return route.continue();
    saveCalls++;assert.equal((await route.fetch()).status(),200);return route.abort();
   },{times:1});
   await page.getByRole('button',{name:'حفظ المسودة',exact:true}).click();
   await page.getByText('تعذر تأكيد العملية. أعد التحميل للتحقق.',{exact:true}).waitFor();
   assert.equal(await page.getByRole('button',{name:'حفظ المسودة',exact:true}).isDisabled(),true);
   assert.equal(await page.getByRole('button',{name:'نشر المسودة',exact:true}).isDisabled(),true);
   const readback=page.waitForResponse(response=>response.request().method()==='GET'&&new URL(response.url()).pathname==='/operator/appearance/apps/merchant'&&response.status()===200);
   await page.getByRole('button',{name:'إعادة التحميل',exact:true}).click();
   assert.equal((await (await readback).json()).draft.accent,'#2455E6');
   await page.getByRole('button',{name:'نشر المسودة',exact:true}).click({trial:true});
   assert.equal(await accent.inputValue(),'#2455E6');
   assert.equal(saveCalls,1);
   await openOperatorSection(page,'السياسات');
   if(!await page.getByText(`العمولة الحالية · ${(commission.commissionBps/100).toFixed(2)}%`,{exact:true}).isVisible()){
    await page.getByLabel('متجر العمولة').click();
    await page.locator('.ant-select-item-option-content').filter({hasText:`${commission.storeName} · #${commission.storeId}`}).click();
   }
   await page.getByText(`العمولة الحالية · ${(commission.commissionBps/100).toFixed(2)}%`,{exact:true}).waitFor();
   let commissionWrites=0;
   const watchCommission=request=>{if(request.method()==='PUT'&&/\/operator\/stores\/\d+\/commission-policy$/.test(new URL(request.url()).pathname))commissionWrites++};
   page.on('request',watchCommission);
   await page.locator('#commission-bps').waitFor();
   assert.equal(await page.locator('#commission-bps').inputValue(),'');
   await openOperatorSection(page,'دفتر الأستاذ');
   await page.getByRole('link',{name:'إدارة سياسة العمولة'}).waitFor();
   assert.equal(await page.locator('#commission-bps').isVisible(),false);
   assert.equal(commissionWrites,0);
   page.off('request',watchCommission);
   await openOperatorSection(page,'الرئيسية');
   const supportRoute=url=>url.pathname==='/operator/support/cases'&&url.searchParams.get('state')==='open';
   const cases=Array.from({length:50},(_,i)=>({id:50-i,orderId:50-i,latestMessageId:50-i,
    subject:'حالة اختبار',state:'open',createdAt:'2026-01-01T00:00:00Z',resolution:null}));
   await page.route(supportRoute,route=>route.fulfill({json:{items:cases,more:true}}));
   const refreshOverview=page.getByRole('button',{name:'تحديث الرئيسية'});
   const supportBadge=page.getByRole('button',{name:'حالات الدعم',exact:true}).locator('..');
   await refreshOverview.click();
   await supportBadge.getByText('50+',{exact:true}).waitFor();
   await page.unroute(supportRoute);
   await page.route(supportRoute,route=>route.fulfill({status:503,json:{error:'unavailable'}}));
   const failedCount=page.waitForResponse(r=>supportRoute(new URL(r.url()))&&r.status()===503);
   await refreshOverview.click();
   await failedCount;
   await supportBadge.getByText('—',{exact:true}).waitFor();
   await page.unroute(supportRoute);
   const recovered=page.waitForResponse(r=>supportRoute(new URL(r.url()))&&r.status()===200);
   await refreshOverview.click();
   await recovered;
   const unsettledRoute=url=>url.pathname==='/operator/orders/unsettled';
   await page.route(unsettledRoute,route=>route.fulfill({json:[
    {orderId:901,storeId:1,currency:'YER',totalMinor:100,commissionBps:100},
    {orderId:902,storeId:2,currency:'USD',totalMinor:200,commissionBps:null},
    {orderId:9021,storeId:3,currency:'USD',totalMinor:300,commissionBps:null}
   ]}));
   let releaseCaptains,captainsStarted;
   const heldCaptains=new Promise(resolve=>{releaseCaptains=resolve});
   const startedCaptains=new Promise(resolve=>{captainsStarted=resolve});
   const captainRoute=url=>url.pathname==='/operator/captains';
   const holdCaptains=async route=>{captainsStarted();await heldCaptains;await route.continue()};
   await page.route(captainRoute,holdCaptains);
   try{
    await page.getByRole('button',{name:'تحديث الرئيسية'}).click();
    await startedCaptains;
    await page.getByRole('button',{name:'تسوية الطلبات',exact:true}).click();
    await page.getByText('طلبات تحتاج مطابقة شروط العمولة: 2',{exact:true}).waitFor();
   }finally{releaseCaptains();await page.unroute(captainRoute,holdCaptains)}
   const rows=page.getByRole('row').filter({has:page.getByRole('button',{name:'عرض الدفتر',exact:true})});
   assert.match(await rows.first().innerText(),/902/);
   await rows.first().getByRole('button',{name:'عرض الدفتر',exact:true}).click();
   await page.getByLabel('البحث في طلبات التسوية المحمّلة').waitFor();
   assert.equal(await page.getByLabel('البحث في طلبات التسوية المحمّلة').inputValue(),'902');
   const queue=page.getByRole('region',{name:'طلبات مكتملة بانتظار التسوية'});
   await queue.getByRole('cell',{name:'902',exact:true}).waitFor();
   assert.equal(await queue.getByRole('cell',{name:'9021',exact:true}).count(),0,'A referred order must match its exact ID');
   const searchQueue=page.getByLabel('البحث في طلبات التسوية المحمّلة');
   await searchQueue.fill('');await searchQueue.fill('902');
   await queue.getByRole('cell',{name:'9021',exact:true}).waitFor();
   await page.unroute(unsettledRoute);
   await page.route(unsettledRoute,route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
   await page.getByRole('button',{name:'تحديث الدفتر',exact:true}).click();
   await page.getByText('الدفتر غير محدّث. حدّث البيانات قبل تنفيذ التسوية.',{exact:true}).waitFor();
   assert.equal(await queue.getByRole('cell',{name:'9021',exact:true}).count(),0,'Failed reads must clear stale ledger rows');
   let releaseOld,startOld;
   const oldStarted=new Promise(resolve=>{startOld=resolve});
   const oldHeld=new Promise(resolve=>{releaseOld=resolve});
   await page.route(unsettledRoute,async route=>{
    startOld();await oldHeld;
    await route.fulfill({json:[{orderId:999,storeId:1,currency:'YER',totalMinor:100,commissionBps:null}]});
   },{times:1});
   await page.getByRole('button',{name:'تحديث الدفتر',exact:true}).click();
   await oldStarted;
   await openOperatorSection(page,'الرئيسية');
   await page.route(unsettledRoute,route=>route.fulfill({json:[
    {orderId:903,storeId:2,currency:'YER',totalMinor:200,commissionBps:null}
   ]}));
   await openOperatorSection(page,'دفتر الأستاذ');
   await queue.getByRole('cell',{name:'903',exact:true}).waitFor();
   const oldResponse=page.waitForResponse(r=>unsettledRoute(new URL(r.url())));
   releaseOld();await oldResponse;
   await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
   assert.equal(await queue.getByRole('cell',{name:'999',exact:true}).count(),0,'An older response must not replace the current ledger');
   await queue.getByRole('cell',{name:'903',exact:true}).waitFor();
   await coverage.finish(page);
   await page.close();
   console.log('PASS Operator analytics failed refresh discards stale data and recovers');
   return;
  }
  if(process.argv[2]==='--store-shortcut'){
   const page=await openOperatorApp(operatorCreds);
   const {storeIds:[selected,other],name,city}=nonOperatorCreds;
   await page.setViewportSize({width:390,height:844});
   await page.getByRole('button',{name:'مراجعة المتاجر',exact:true}).waitFor();
   let releaseOrders,ordersStarted;
   const heldOrders=new Promise(resolve=>{releaseOrders=resolve});
   const startedOrders=new Promise(resolve=>{ordersStarted=resolve});
   const ordersRoute=url=>url.pathname==='/operator/orders/unsettled';
   const holdOrders=async route=>{ordersStarted();await heldOrders;await route.continue()};
   await page.route(ordersRoute,holdOrders);
   try{
    await page.getByRole('button',{name:'تحديث الرئيسية'}).click();
    await startedOrders;
    await page.getByRole('button',{name:'مراجعة المتاجر',exact:true}).click();
    await page.locator('.operator-work-row').filter({hasText:'#'+selected})
     .getByRole('button',{name:'عرض المتجر',exact:true}).waitFor();
   }finally{releaseOrders();await page.unroute(ordersRoute,holdOrders)}
   await page.setViewportSize({width:1280,height:800});
   const search=page.getByLabel('البحث في الأقسام والمتاجر والحملات وحالات الدعم',{exact:true});
   const list=page.getByLabel('البحث في قائمة مراجعة المتاجر',{exact:true});
   const localized=String(selected).replace(/[0-9]/g,digit=>'٠١٢٣٤٥٦٧٨٩'[Number(digit)]);
   const choose=async()=>{
    await search.fill(localized);
    await page.getByText(name+' · '+city+' · #'+selected,{exact:true}).click();
    await page.getByRole('row').filter({has:page.getByRole('cell',{name:String(selected),exact:true})}).waitFor();
    await page.getByText(`تصفية على طلب المتجر رقم #${selected}`,{exact:true}).waitFor();
    assert.equal(await list.inputValue(),'');
    assert.equal(await page.getByRole('row').filter({has:page.getByRole('cell',{name:String(other),exact:true})}).count(),0);
   };
   await choose();
   await list.fill(name);
   await page.getByRole('row').filter({has:page.getByRole('cell',{name:String(other),exact:true})}).waitFor();
   await choose();
   await page.evaluate(id=>{window.location.hash=`#/stores//${id}///`;},selected);
   await page.getByText(`تصفية على طلب المتجر رقم #${selected}`,{exact:true}).waitFor();
   await page.evaluate(()=>{window.location.hash='#/unknown';});
   await page.getByRole('heading',{name:'الرئيسية',exact:true}).waitFor();
   for(const [section,heading] of [
    ['السياسات','تخصيص تطبيق التاجر'],
    ['التحليلات','ملخص المنصة المباشر'],
    ['العروض والكوبونات','كوبونات المتاجر المفعّلة بتمويل التاجر'],
    ['الأسطول والمركبات','الملف التشغيلي الحالي لمركبات الكباتن'],
    ['الطرود واللوجستيات','طلبات توصيل الطرود المستقلة'],
    ['نقل الركاب','رحلات نقل الركاب المستقلة'],
   ]){
    await openOperatorSection(page,section);
    const panel=page.getByRole('tabpanel',{name:section,exact:true});
    await panel.getByText(heading,{exact:true}).waitFor();
    if(section==='السياسات'){
     await panel.getByText('العمولات والاتفاقيات',{exact:true}).waitFor();
     await panel.getByRole('button',{name:'تحديث السياسات',exact:true}).waitFor();
    }
    if(section==='التحليلات'){
     await panel.getByText('المتاجر المنشورة',{exact:true}).waitFor();
     const summary=days=>url=>url.pathname==='/operator/analytics/summary'&&url.searchParams.get('days')===String(days);
     const windowAt=value=>panel.getByTestId('analytics-window').locator('time[datetime=\"'+value+'\"]');
     const readPeriod=async response=>{
      const {from,until}=await response.json();
      return until;
     };
     const actual7=page.waitForResponse(response=>summary(7)(new URL(response.url()))&&response.status()===200);
     await panel.getByRole('button',{name:'تحديث التحليلات',exact:true}).click();
     const sevenDays=await readPeriod(await actual7);
     await windowAt(sevenDays).waitFor();
     await page.route(summary(30),route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
     await panel.getByText('آخر 30 يومًا',{exact:true}).click();
     await panel.getByText('تعذر تحميل تحليلات المنصة حاليًا.',{exact:true}).waitFor();
     assert.equal(await windowAt(sevenDays).count(),0,'Failed window must not display another window’s figures');
     assert.equal(await panel.getByText('لا توجد مبيعات مكتملة خلال الفترة',{exact:true}).count(),0,'A failed read is not an empty report');
     const recovery=page.waitForResponse(response=>summary(30)(new URL(response.url()))&&response.status()===200);
     await panel.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
     const thirtyDays=await readPeriod(await recovery);
     assert.notEqual(thirtyDays,sevenDays);
     await windowAt(thirtyDays).waitFor();
     await panel.getByText('تعذر تحميل تحليلات المنصة حاليًا.',{exact:true}).waitFor({state:'hidden'});

     let releaseOlder;
     const holdOlder=new Promise(resolve=>{releaseOlder=resolve;});
     const started=page.waitForRequest(r=>summary(7)(new URL(r.url())));
     await page.route(summary(7),async route=>{
      const original=await route.fetch();
      await holdOlder;
      await route.fulfill({response:original});
     },{times:1});
     try {
      await panel.getByText('آخر 7 أيام',{exact:true}).click();
      await started;
      const latest=page.waitForResponse(response=>summary(30)(new URL(response.url()))&&response.status()===200);
      await panel.getByText('آخر 30 يومًا',{exact:true}).click();
      const latestPeriod=await readPeriod(await latest);
      await windowAt(latestPeriod).waitFor();
      const older=page.waitForResponse(response=>summary(7)(new URL(response.url()))&&response.status()===200);
      releaseOlder();
      const stalePeriod=await readPeriod(await older);
      await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
      assert.equal(await windowAt(stalePeriod).count(),0,'A delayed response cannot replace the selected window');
      await windowAt(latestPeriod).waitFor();
     } finally {
      releaseOlder();
     }
     console.log('PASS analytics uses the selected window after failure, retry and delayed replies');
    }
   }
   console.log('PASS Operator opens a same-name Store by Arabic ID and resets manual filtering on reselection');
   await coverage.finishAll();
   return;
  }

  if(process.argv[2]==='--return-payment-evidence'){
   const page=await openOperatorApp(operatorCreds);
   const {orderId,entryId,itemId,version}=nonOperatorCreds;
   const endpoint='/operator/returns/payment-evidence';
   let writes=0;
   page.on('request',r=>{if(new URL(r.url()).pathname===endpoint&&r.method()!=='GET')writes++});
   await openOperatorSection(page,'أدلة دفع المرتجعات');
   const paid=page.getByRole('row').filter({hasText:new RegExp(`طلب ${orderId} · متجر`)});
   await paid.getByText('تسوية داخلية مثبتة',{exact:true}).waitFor();
   await paid.getByText(new RegExp(`تسوية #${entryId}`)).waitFor();
   await page.getByText(/ليست إثبات دفع من مزوّد خارجي/).waitFor();
   const older=page.getByRole('button',{name:'عرض نتائج أقدم',exact:true});
   await page.route(u=>u.pathname===endpoint&&u.searchParams.has('beforeOrder'),
    route=>route.fulfill({status:503,json:{error:'unavailable'}}),{times:1});
   await older.click();
   await page.getByRole('alert').filter({hasText:'تعذّر قراءة أدلة الدفع للمرتجعات'}).waitFor();
   assert.equal(await page.getByText('لا توجد مرتجعات مفحوصة في هذه الصفحة.',{exact:true}).count(),0);
   assert.equal(await paid.count(),0);
   // A 200 reply that reuses one journal entry for two movements is not
   // evidence the server can produce; it must stay an error, never a state.
   let malformed=0;
   await page.route(u=>u.pathname===endpoint&&u.searchParams.has('beforeOrder'),async route=>{
    const body=await (await route.fetch()).json();
    const released=body.items.find(item=>item.orderId===9750);
    assert.ok(released&&released.holdEntryId,'the older page carries the conflicting synthetic return');
    released.paymentState='released';
    released.releaseEntryId=released.holdEntryId;
    malformed++;
    await route.fulfill({status:200,json:body});
   },{times:1});
   const malformedReply=page.waitForResponse(r=>new URL(r.url()).pathname===endpoint&&new URL(r.url()).searchParams.has('beforeOrder'));
   await page.getByRole('button',{name:'إعادة القراءة',exact:true}).click();
   await malformedReply;
   await page.getByRole('button',{name:'إعادة القراءة',exact:true}).waitFor();
   await page.getByRole('alert').filter({hasText:'تعذّر قراءة أدلة الدفع للمرتجعات'}).waitFor();
   assert.equal(malformed,1);
   assert.equal(await page.getByRole('row').filter({hasText:/طلب 975[0-9] · متجر/}).count(),0,'Malformed evidence never renders a payment state');
   await page.getByRole('button',{name:'إعادة القراءة',exact:true}).click();
   const conflict=page.getByRole('row').filter({hasText:/طلب 9750 · متجر/});
   await conflict.getByText('تعارض في أدلة الدفع',{exact:true}).waitFor();
   assert.equal(await older.count(),0);
   await page.getByRole('button',{name:'أحدث الفحوص',exact:true}).click();
   await paid.waitFor();
   assert.equal(writes,0);
   const attestPath='/operator/returns/'+orderId+'/items/'+itemId+'/evidence-attestation';
   let sent=0;
   page.on('request',r=>{if(new URL(r.url()).pathname===attestPath&&r.method()==='PUT')sent++});
   await paid.getByText('تغيّرت الأدلة منذ المراجعة',{exact:true}).waitFor();
   const button=paid.getByRole('button',{name:'توثيق المراجعة',exact:true});
   await button.click();
   await page.getByRole('button',{name:'رجوع',exact:true}).click();
   assert.equal(sent,0);
   await button.click();
   await page.route(u=>u.pathname===attestPath,async route=>{
    assert.deepEqual(route.request().postDataJSON(),{version});
    assert.equal((await route.fetch()).status(),200);
    await route.abort();
   },{times:1});
   await page.getByRole('button',{name:'تأكيد التوثيق',exact:true}).click();
   await paid.getByText('موثّقة لهذه النسخة',{exact:true}).waitFor();
   await page.getByText('تم التحقق من توثيق المراجعة دون تكرار الإجراء.',{exact:true}).waitFor();
   assert.equal(sent,1);
   await page.getByRole('button',{name:'أحدث الفحوص',exact:true}).click();
   await paid.getByText('موثّقة لهذه النسخة',{exact:true}).waitFor();
   console.log('PASS Operator dismisses without writing and recovers a committed exact-version attestation without replay');
   await coverage.finishAll();
   console.log('PASS Operator reads exact internal payment evidence across pages and retries outage without writing');
   return;
  }

  if(process.argv[2]==='--branch-geography'){
   const page=await openOperatorApp(operatorCreds);
   await openOperatorSection(page,'المدن ومناطق الخدمة');
   const {id,name}=nonOperatorCreds;
   const target=url+'/operator/service-areas/'+id;
   const row=page.getByRole('row').filter({hasText:name});
   const stop=row.getByRole('button',{name:'إيقاف',exact:true});
   const visibleDialog=page.getByText(`إيقاف منطقة ${name}؟`,{exact:true});
   let writes=0;
   page.on('request',r=>{if(r.url()===target&&r.method()==='PUT')writes++});
   await stop.click();
   await visibleDialog.waitFor();
   await page.getByRole('button',{name:'رجوع',exact:true}).click();
   await visibleDialog.waitFor({state:'hidden'});
   assert.equal(writes,0);
   await stop.click();
   await page.getByText('يوقف أهلية هذه المنطقة للطلبات الجديدة، مع حفظ الفروع والعناوين والطلبات القائمة.',{exact:true}).waitFor();
   const changed=page.waitForResponse(r=>r.url()===target&&r.request().method()==='PUT');
   await page.getByRole('button',{name:'تأكيد الإيقاف',exact:true}).click();
   const response=await changed;
   assert.equal(response.status(),200);
   assert.equal((await response.json()).active,false);
   const enableArea=row.getByRole('button',{name:'تفعيل',exact:true});
   await enableArea.waitFor();
   assert.equal(writes,1);
   await row.getByRole('button',{name:'إيقاف المدينة',exact:true}).click();
   await page.getByText('يوقف أهلية مناطق هذه المدينة للطلبات الجديدة، مع حفظ الفروع والعناوين والطلبات القائمة.',{exact:true}).waitFor();
   const cityChanged=page.waitForResponse(r=>r.url()===url+'/operator/cities/'+nonOperatorCreds.cityId&&r.request().method()==='PUT');
   await page.getByRole('button',{name:'تأكيد الإيقاف',exact:true}).click();
   assert.equal((await cityChanged).status(),200);
   await row.getByRole('button',{name:'تفعيل المدينة',exact:true}).waitFor();
   assert.ok(await enableArea.isDisabled());
   await row.getByRole('button',{name:'تفعيل المدينة',exact:true}).click();
   await row.getByRole('button',{name:'إيقاف المدينة',exact:true}).waitFor();
   assert.ok(await enableArea.isEnabled());
   console.log('PASS Operator dismisses without a write, explicitly retires an area and confirms a city stop');
   return;
  }
  if (process.argv[2] === '--geography') {
   const page = await openOperatorApp(operatorCreds);
   const initialGeoRead = page.waitForResponse(response => response.url() === url + '/operator/service-areas' && response.request().method()==='GET');
   await openOperatorSection(page,'المدن ومناطق الخدمة');
   await (await initialGeoRead).finished();
   const geographyPanel = page.getByRole('tabpanel', { name: 'المدن ومناطق الخدمة' });
   await page.getByText('الاسم وحده لا يثبت حدودًا جغرافية أو تغطية فعلية', { exact: false }).waitFor();
   const stamp = Date.now();
   const cityName = `اختبار مدينة ${stamp}`;
   const areaName = `اختبار منطقة ${stamp}`;
   let cityWrite;
   page.on('request', request => {
    if (request.method() === 'POST' && new URL(request.url()).pathname === '/operator/cities') cityWrite = request.postDataJSON();
   });
   let deliverOlder;
   const olderReply = new Promise(resolve => { deliverOlder = resolve; });
   let capturedOlder;
   const olderCaptured = new Promise(resolve => { capturedOlder = resolve; });
   await page.route(url + '/operator/service-areas', async route => {
    const snapshot = await route.fetch();
    capturedOlder();
    await olderReply;
    await route.fulfill({response:snapshot});
   }, {times:1});
   await geographyPanel.getByRole('button', {name:'تحديث القائمة'}).click();
   await olderCaptured;
   const cityResponse = page.waitForResponse(response => response.url() === url + '/operator/cities' && response.request().method() === 'POST');
   await page.getByLabel('اسم المدينة').fill(cityName);
   await page.getByLabel('رمز الدولة').fill('YE');
   await page.getByRole('button', { name: 'إضافة المدينة' }).click();
   const createdCity = await cityResponse;
   assert.equal(createdCity.status(), 200);
   const city = await createdCity.json();
   assert.deepEqual(cityWrite, { name: cityName, countryCode: 'YE' });
   assert.equal(city.name, cityName);
   assert.equal(city.active, true);

   await page.getByRole('combobox', { name: 'المدينة' }).fill(cityName);
   await page.getByRole('option', { name: `${cityName} (YE)` }).waitFor();
   const oldRead = page.waitForResponse(response => response.url() === url + '/operator/service-areas' && response.request().method()==='GET');
   deliverOlder();
   await (await oldRead).finished();
   await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
   assert.equal(await page.getByRole('option', { name: `${cityName} (YE)` }).count(),1,'stale geography GET must not replace the post-create results');
   await page.getByRole('option', { name: `${cityName} (YE)` }).click();
   const areaResponse = page.waitForResponse(response => response.url() === url + `/operator/cities/${city.id}/service-areas` && response.request().method() === 'POST');
   await page.getByLabel('اسم المنطقة').fill(areaName);
   await page.getByRole('button', { name: 'إضافة المنطقة' }).click();
   const createdArea = await areaResponse;
   assert.equal(createdArea.status(), 200);
   const area = await createdArea.json();
   assert.equal(area.cityId, city.id);
   assert.equal(area.name, areaName);
   const areaRow = page.locator('tr').filter({ hasText: cityName }).filter({ hasText: areaName });
   for (let pageNumber = 0; pageNumber < 10 && !(await areaRow.isVisible()); pageNumber++) {
    const nextPage = page.locator('.ant-pagination-next');
    if (await nextPage.getAttribute('aria-disabled') === 'true') break;
    await nextPage.click();
   }
   await areaRow.waitFor();

   await areaRow.getByRole('button', { name: 'إيقاف', exact: true }).click();
   const [areaOffResponse] = await Promise.all([
    page.waitForResponse(response => response.url() === url + `/operator/service-areas/${area.id}` && response.request().method() === 'PUT'),
    page.getByRole('button',{name:'تأكيد الإيقاف',exact:true}).click(),
   ]);
   assert.equal(areaOffResponse.status(), 200);
   await areaRow.getByRole('button', { name: 'تفعيل', exact: true }).waitFor();
   await areaRow.getByRole('button', { name: 'تفعيل', exact: true }).click();
   await areaRow.getByRole('button', { name: 'إيقاف', exact: true }).waitFor();
   const publicAreas = await page.evaluate(async () => {
    const response = await fetch('/public/service-areas');
    return { status: response.status, rows: await response.json() };
   });
   assert.equal(publicAreas.status, 200);
   assert.ok(publicAreas.rows.some(row => row.serviceAreaId === area.id && row.cityId === city.id));

   await areaRow.getByRole('button', { name: 'إيقاف المدينة' }).click();
   const [updatedCity] = await Promise.all([
    page.waitForResponse(response => response.url() === url + `/operator/cities/${city.id}` && response.request().method() === 'PUT'),
    page.getByRole('button',{name:'تأكيد الإيقاف',exact:true}).click(),
   ]);
   assert.equal(updatedCity.status(), 200);
   assert.equal((await updatedCity.json()).active, false);
   await geographyPanel.getByRole('button', { name: 'تحديث القائمة' }).click();
   await page.locator('tr').filter({ hasText: cityName }).getByText('موقوفة', { exact: true }).waitFor();
   const cleanup = await page.evaluate(async () => {
    const list = await fetch('/operator/service-areas');
    if (!list.ok) return { status: list.status };
    const rows = await list.json();
    const requests = [];
    for (const row of rows) {
     if (row.cityName.startsWith('اختبار مدينة ') && row.serviceAreaId && row.serviceAreaName?.startsWith('اختبار منطقة ') && row.serviceAreaActive) {
      requests.push(fetch(`/operator/service-areas/${row.serviceAreaId}`, { method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: row.serviceAreaName, active: false, revision: row.serviceAreaRevision }) }));
     }
    }
    const areas = await Promise.all(requests);
    if (areas.some(response => !response.ok)) return { status: areas.find(response => !response.ok).status };
    const cities = [...new Map(rows.filter(row => row.cityName.startsWith('اختبار مدينة ') && row.cityActive).map(row => [row.cityId, row])).values()];
    for (const row of cities) {
     const response = await fetch(`/operator/cities/${row.cityId}`, { method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: row.cityName, countryCode: row.countryCode, active: false, revision: row.cityRevision }) });
     if (!response.ok) return { status: response.status };
    }
    const active = await fetch('/public/service-areas');
    const publicRows = await active.json();
    return { status: active.status, noSyntheticActiveRows: !publicRows.some(row => row.cityName.startsWith('اختبار مدينة ')) };
   });
   assert.equal(cleanup.status, 200);
   assert.equal(cleanup.noSyntheticActiveRows, true);
   console.log('PASS Operator creates managed geography, revisions serviceability names, publishes active areas and safely deactivates test records');
   await coverage.finish(page);
   await page.close();
   return;
  }

  const exerciseWalletReconciliation=async(page,personId,secondOperator)=>{
   const endpoint=url+'/operator/wallets/reconcile';
   const references=[1,2,3].map(n=>'23300000-0000-4000-8000-00000000000'+n);
   const select=()=>openOperatorSection(page,'مطابقة شحن المحافظ');
   const reference=page.getByLabel('مرجع التحويل الأصلي',{exact:true});
   const send=page.getByRole('button',{name:'مطابقة التحويل',exact:true});
   const requests=[];
   let first=true;
   await page.route(endpoint,async route=>{
    assert.equal(route.request().method(),'POST');
    const body=route.request().postDataJSON();
    requests.push(body);
    if(first){
     first=false;
     const committed=await route.fetch();
     assert.equal(committed.status(),200);
     const result=await committed.json();
     assert.equal(result.status,'confirmed');
     assert.equal(result.personId,personId);
     assert.equal(result.grossMinor,250);
     assert.equal(result.feeMinor,5);
     assert.equal(result.netMinor,245);
     assert.ok(result.entryId>0);
     await route.abort();
    }else await route.continue();
   });
   await select();
   for(const invalid of ['', 'not-a-reference','00000000-0000-0000-0000-000000000000']){
    await reference.fill(invalid);
    await send.click();
    await page.getByText('أدخل مرجع التحويل الأصلي بصيغة صحيحة.',{exact:true}).waitFor();
    assert.equal(requests.length,0);
   }
   await reference.fill(references[0]);
   await send.click();
   await page.getByText('لم تتضح نتيجة المطابقة. أعد المحاولة بالمرجع نفسه للتحقق من النتيجة.',{exact:true}).waitFor();
   assert.deepEqual(requests,[{provider:'synthetic-a',reference:references[0]}]);
   assert.equal(await reference.isDisabled(),true);
   await coverage.checkpoint(page);
   await page.reload();
   await select();
   await page.getByText('تحقق من نتيجة المحاولة بالمرجع نفسه قبل متابعة مرجع آخر.',{exact:true}).waitFor();
   assert.equal(await reference.inputValue(),references[0]);
   assert.equal(await reference.isDisabled(),true);
   assert.equal(requests.length,1,'reloading must not replay a reconciliation');
   if(secondOperator){
    const login=async([email,password])=>{
     await page.getByLabel('البريد الإلكتروني').fill(email);
     await page.getByLabel('كلمة المرور').fill(password);
     await page.getByRole('button',{name:'دخول',exact:true}).click();
    };
    await operatorLogout(page);
    await login(secondOperator);
    await select();
    assert.equal(await reference.inputValue(),'','another operator must not see the retained reference');
    assert.equal(await reference.isEnabled(),true);
    await operatorLogout(page);
    await login(operatorCreds);
    await select();
    await page.getByText('تحقق من نتيجة المحاولة بالمرجع نفسه قبل متابعة مرجع آخر.',{exact:true}).waitFor();
    assert.equal(await reference.inputValue(),references[0]);
    assert.equal(requests.length,1,'account switching must not replay a reconciliation');
   }
   const retry=page.waitForResponse(r=>r.url()===endpoint&&r.request().method()==='POST');
   await send.click();
   const confirmed=await retry;
   assert.equal(confirmed.status(),200);
   const confirmedBody=await confirmed.json();
   assert.equal(confirmedBody.status,'confirmed');
   assert.ok(confirmedBody.entryId>0);
   await page.getByText('تحويل مؤكد',{exact:true}).waitFor();
   await page.getByText('2.50 YER',{exact:true}).waitFor();
   await page.getByText('0.05 YER',{exact:true}).waitFor();
   await page.getByText('2.45 YER',{exact:true}).waitFor();
   assert.deepEqual(requests[1],requests[0]);
   for(const [index,status,label] of [[1,'pending','قيد الانتظار'],[2,'failed','فشل التحويل']]){
    await reference.fill(references[index]);
    const response=page.waitForResponse(r=>r.url()===endpoint&&r.request().method()==='POST');
    await send.click();
    const r=await response;
    assert.equal(r.status(),200);
    const value=await r.json();
    assert.equal(value.status,status);
    assert.equal(value.entryId,null);
    await page.getByText(label,{exact:true}).waitFor();
    await page.getByText('لا يوجد قيد مؤكد',{exact:true}).waitFor();
   }
   assert.equal(requests.length,4);
   await page.unroute(endpoint);
   console.log('PASS Operator reconciles confirmed, pending and failed references and recovers a committed result after reload');
  };
  if(process.argv[2]==='--agreement-preview'){
   const page=await openOperatorApp(operatorCreds);
   const storeId=nonOperatorCreds;
   await openOperatorSection(page,'دفتر الأستاذ');
   const panel=page.getByRole('region',{name:'معاينة الاتفاقيات التجريبية'});
   const verifyPreviewWidth=async(width)=>{
    await page.setViewportSize({width,height:800});
    // Wait for viewport media queries and layout transitions to settle before measuring.
    const measure=el=>({client:el.clientWidth,scroll:el.scrollWidth,viewport:innerWidth,document:document.documentElement.scrollWidth,overflow:[...el.querySelectorAll('*')].filter(n=>n.clientWidth>0&&n.scrollWidth>n.clientWidth+1).slice(0,12).map(n=>({tag:n.tagName,cls:String(n.className).slice(0,100),client:n.clientWidth,scroll:n.scrollWidth}))});
    await page.waitForFunction(expected=>innerWidth===expected,width);
    await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
    const geometry=await panel.evaluate(measure);
    assert.ok(geometry.scroll<=geometry.client+1&&geometry.document<=geometry.viewport+1,'Preview must fit width '+width+' '+JSON.stringify(geometry));
   };
   await verifyPreviewWidth(320);
   const store=panel.getByRole('combobox',{name:'المتجر'});
   await store.fill('متجر سريع');
   await page.getByRole('option',{name:new RegExp('· '+storeId+'$')}).waitFor({state:'attached'});
   await store.press('Enter');
   const amount=panel.getByLabel('المبلغ بوحدات العملة الصغرى');
   await amount.fill('١٠٠٠٠');
   const endpoint=url+'/operator/stores/'+storeId+'/agreement-preview';
   let reads=0;
   await page.route(endpoint+'?*',route=>{
    assert.equal(route.request().method(),'GET');
    if(++reads===1)return route.fulfill({status:503,json:{code:'unavailable'}});
    return route.continue();
   });
   const show=panel.getByRole('button',{name:'عرض المعاينة'});
   await show.click();
   await panel.getByRole('alert').waitFor();
   assert.equal(await amount.inputValue(),'١٠٠٠٠');
   await verifyPreviewWidth(320);
   await show.click();
   await panel.getByText('YER · 4.00%',{exact:true}).waitFor();
   await panel.getByText((400).toLocaleString('ar'),{exact:true}).waitFor();
   await panel.getByText((9600).toLocaleString('ar'),{exact:true}).waitFor();
   if(process.env.BTHWANI_PREVIEW_SCREENSHOT)await panel.screenshot({path:process.env.BTHWANI_PREVIEW_SCREENSHOT});
   for(const width of [1024,320,390,1280,320])await verifyPreviewWidth(width);
   await amount.fill('0');
   assert.equal(await panel.getByText('YER · 4.00%',{exact:true}).count(),0);
   await show.click();
   await panel.getByText('YER · 4.00%',{exact:true}).waitFor();
   assert.equal(reads,3);
   console.log('PASS Operator synthetic agreement preview, retry and input invalidation');
   return;
  }

  if(process.argv[2]==='--wallet-recovery'){
   const page=await openOperatorApp(operatorCreds);
   await exerciseWalletReconciliation(page,customerPersonId,returnStoreName);
   return;
  }

  if (process.argv[2] === '--ledger-reconciliation') {
   const page=await openOperatorApp(operatorCreds);
   await openOperatorSection(page,'دفتر الأستاذ');
   const search=page.getByLabel('البحث في الحسابات المحمّلة',{exact:true});
   await search.fill(String(nonOperatorCreds));
   const row=page.getByRole('row').filter({has:page.getByRole('cell',{name:String(nonOperatorCreds),exact:true})});
   const endpoint=url+'/operator/ledger/accounts/'+nonOperatorCreds+'/reconciliation';
   await page.route(endpoint,route=>route.fulfill({status:503,json:{code:'unavailable'}}),{times:1});
   const action=row.getByRole('button',{name:'مطابقة الحساب',exact:true});
   await action.focus();
   await action.press('Enter');
   await page.getByText('تعذّر التحقق من الحساب. أعد المحاولة.',{exact:true}).waitFor();
   await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
   await page.getByText('فرق في الرصيد',{exact:true}).waitFor();
   const refreshed=page.waitForResponse(r=>r.url()===endpoint&&r.status()===200);
   await page.getByRole('button',{name:'تحديث المطابقة',exact:true}).click();
   await refreshed;
   await page.getByText('فرق في الرصيد',{exact:true}).waitFor();
   await page.setViewportSize({width:390,height:844});
   const reconciliation=page.getByRole('region',{name:'مطابقة الحساب',exact:true});
   await reconciliation.focus();
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
   const png=await require('../_shared/visual-baseline.cjs').assertVisualBaseline(reconciliation,path.join(__dirname,'ledger-reconciliation.png'));
   if(process.env.BTHWANI_VISUAL_EVIDENCE)require('node:fs').writeFileSync(process.env.BTHWANI_VISUAL_EVIDENCE,png);
   await page.getByRole('button',{name:'إغلاق',exact:true}).click();
   await page.getByLabel('البحث في القيود المحمّلة',{exact:true}).fill(String(customerPersonId));
   const entryRow=page.getByRole('row').filter({has:page.getByRole('cell',{name:String(customerPersonId),exact:true})});
   const entryEndpoint=url+'/operator/ledger/entries/'+customerPersonId+'/reconciliation';
   await page.route(entryEndpoint,route=>route.fulfill({status:503,json:{code:'unavailable'}}),{times:1});
   await entryRow.getByRole('button',{name:'مطابقة القيد',exact:true}).click();
   await page.getByText('تعذّر التحقق من القيد. أعد المحاولة.',{exact:true}).waitFor();
   await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
   await page.getByText('القيد متوازن',{exact:true}).waitFor();
   const entryRefresh=page.waitForResponse(r=>r.url()===entryEndpoint&&r.status()===200);
   await page.getByRole('button',{name:'تحديث المطابقة',exact:true}).click();
   await entryRefresh;
   await page.getByText('القيد متوازن',{exact:true}).waitFor();
   await page.getByRole('button',{name:'إغلاق',exact:true}).click();
   console.log('PASS Operator reconciliation failure, retry and refresh');
   return;
  }

  if (process.argv[2] === '--platform-cash') {
   const page=await openOperatorApp(operatorCreds);
   await openOperatorSection(page,'دفتر الأستاذ');
   const panel=page.getByRole('region',{name:'تسوية عهدة الدفع عند الاستلام (COD)'});
   const row=panel.getByRole('row').filter({has:page.getByRole('cell',{name:'#'+nonOperatorCreds,exact:true})});
   await row.getByText('يحتفظ الكابتن بالنقد',{exact:true}).waitFor();
   await row.getByText('لا يتطلب تسليماً نقدياً',{exact:true}).waitFor();
   assert.equal(await row.getByRole('button',{name:'تأكيد تسليم النقد'}).count(),0);
   console.log('PASS Operator reads retained cash without a handover action');
   return;
  }

  if (process.argv[2] === '--order-terms' || process.argv[2] === '--recorded-cash-settlement') {
   const [legacyId, zeroId] = [nonOperatorCreds, customerPersonId];
   const page = await openOperatorApp(operatorCreds);
   await openOperatorSection(page,'دفتر الأستاذ');
   const queue = page.getByRole('region', { name: 'طلبات مكتملة بانتظار التسوية', exact: true });
   const rowFor = id => queue.locator('tbody tr').filter({
    has: page.locator('td:first-child').filter({ hasText: new RegExp('^' + id + '$') }),
   });
   const unknown = legacyId === null ? null : rowFor(legacyId);
   const zero = rowFor(zeroId);
   if(unknown){
    await unknown.getByText('تحتاج مطابقة الشروط',{exact:true}).waitFor();
    assert.ok(await unknown.getByRole('button',{name:'تسوية الطلب',exact:true}).isDisabled());
   }
   await zero.waitFor();
   const recordedCash = process.argv[2] === '--recorded-cash-settlement';
   assert.equal((await zero.locator('td').nth(4).innerText()).trim(), recordedCash ? '400' : '0');
   const settle=zero.getByRole('button',{name:'تسوية الطلب',exact:true});
   const endpoint=url+'/operator/orders/'+zeroId+'/settle';
   let writes=0, reads=0, receiptId;
   const confirm=page.getByRole('button',{name:'تأكيد التسوية',exact:true});
   await settle.click();
   await confirm.waitFor();
   await page.getByRole('button',{name:'رجوع',exact:true}).click();
   await confirm.waitFor({state:'hidden'});
   await page.route(endpoint,async route=>{
    if(route.request().method()==='POST'){
     assert.equal(++writes,1);
     const committed=await route.fetch();
     assert.equal(committed.status(),200);
     receiptId=(await committed.json()).entryId;
     await route.abort();
    }else{
     reads++;
     if(reads===1)return route.fulfill({status:503,json:{error:'unavailable'}});
     return route.continue();
    }
   });
   await settle.click();
   await confirm.click();
   const verify=page.getByRole('button',{name:`تحقق من القيد للطلب ${zeroId}`,exact:true});
   await verify.waitFor();
   await page.getByText(`لم تتأكد نتيجة تسوية الطلب ${zeroId}. تحقّق من القيد دون إعادة إرسال التسوية.`,{exact:true}).waitFor();
   assert.ok(await settle.isDisabled());
   assert.equal(writes,1);
   await verify.click();
   await page.getByText(new RegExp(`^تمت تسوية الطلب رقم ${zeroId}.*قيد رقم ${receiptId}`)).waitFor();
   await zero.waitFor({state:'detached'});
   assert.equal(writes,1);
   assert.equal(reads,2);
   if(unknown)assert.ok(await unknown.getByRole('button',{name:'تسوية الطلب',exact:true}).isDisabled());
   console.log('PASS Operator confirms once, reads the exact settlement after lost reply, never replays the write');
   return;
  }

  const deniedPage = await openOperatorApp(nonOperatorCreds);
  await deniedPage.getByText('الحساب غير مخول للوصول إلى لوحة المشغل أو موقوف.', { exact: true }).waitFor();
  await deniedPage.getByRole('button', { name: 'تسجيل الخروج' }).click();
  await deniedPage.getByRole('button', { name: 'دخول' }).waitFor();
  await coverage.finish(deniedPage);
  await deniedPage.close();

  const page = await openOperatorApp(operatorCreds);
  await openOperatorSection(page,'اعتماد المتاجر');
  const returnRow = page.locator('tr', { hasText: returnStoreName });
  const publishRow = page.locator('tr', { hasText: publishStoreName });
  await returnRow.waitFor();
  await publishRow.waitFor();

  await returnRow.getByRole('button', { name: 'إعادة للمسودة' }).click();
  await page.getByRole('button', { name: 'تأكيد الإعادة' }).click();
  await page.getByText('ملاحظة المراجعة مطلوبة عند الإعادة للمسودة.', { exact: true }).waitFor();
  await page.getByLabel('ملاحظة المراجعة').fill('يرجى توضيح العنوان');
  await page.getByRole('button', { name: 'تأكيد الإعادة' }).click();
  await returnRow.waitFor({ state: 'detached' });

  await publishRow.getByRole('button', { name: 'اعتماد ونشر' }).click();
  await publishRow.waitFor({ state: 'detached' });
  if(directStoreName){
   const directRow=page.locator('tr',{hasText:directStoreName});
   await directRow.getByRole('button',{name:'اعتماد ونشر',exact:true}).click();
   await directRow.waitFor({state:'detached'});
   await page.getByText(/تم اعتماد ونشر المتجر رقم [0-9]+/).waitFor();
  }



  const admissionWrites = [];
  page.on('request', request => {
   const pathname = new URL(request.url()).pathname;
   if (request.method() === 'PUT' && /^\/operator\/(merchants|captains)\/[^/]+$/.test(pathname)) admissionWrites.push(pathname);
  });
  const exactAdmission = async (kind, buttonName) => {
   const input = page.locator('#'+kind+'-person-id');
   const save = page.getByRole('button', {name:buttonName});
   const before = [...admissionWrites];
   for (const invalid of [String(candidatePersonId)+'.1','0','1e3','9007199254740992','']) {
    await input.fill(invalid);
    await save.click();
    await page.getByText('أدخل رقم شخص صحيحًا.',{exact:true}).waitFor();
    assert.equal(await input.inputValue(),invalid);
    assert.deepEqual(admissionWrites,before);
   }
   const target='/operator/'+(kind==='merchant'?'merchants':'captains')+'/'+candidatePersonId;
   await input.fill(String(candidatePersonId).replace(/[0-9]/g,digit=>String.fromCharCode(0x660+Number(digit))));
   const response=page.waitForResponse(r=>r.url()===url+target&&r.request().method()==='PUT');
   await save.click();
   assert.equal((await response).status(),200);
   assert.deepEqual(admissionWrites,[...before,target]);
  };
  await openOperatorSection(page,'حسابات التجار');
  await exactAdmission('merchant','حفظ حالة التاجر');
  await page.getByText(`تم تحديث التاجر للشخص رقم ${candidatePersonId} إلى نشط.`, { exact: true }).waitFor();
  const merchantRow = page.locator('tr').filter({ has: page.getByRole('cell', { name: String(candidatePersonId), exact: true }) });
  await merchantRow.getByRole('button', { name: 'إيقاف' }).click();
  await page.getByText(`تم تحديث التاجر للشخص رقم ${candidatePersonId} إلى موقوف.`, { exact: true }).waitFor();
  await merchantRow.getByRole('button', { name: 'تفعيل' }).click();
  await page.getByText(`تم تحديث التاجر للشخص رقم ${candidatePersonId} إلى نشط.`, { exact: true }).waitFor();

  await openOperatorSection(page,'إدارة الكباتن');
  await exactAdmission('captain','حفظ حالة الكابتن');
  await page.getByText(`تم تحديث حالة الكابتن للشخص رقم ${candidatePersonId} إلى نشط.`, { exact: true }).waitFor();
  const captainRow = page.locator('tr').filter({ has: page.getByRole('cell', { name: String(candidatePersonId), exact: true }) });
  await captainRow.getByRole('button', { name: 'إيقاف' }).click();
  await page.getByText(`تم تحديث حالة الكابتن للشخص رقم ${candidatePersonId} إلى موقوف.`, { exact: true }).waitFor();
  await captainRow.getByRole('button', { name: 'تفعيل' }).click();
  await page.getByText(`تم تحديث حالة الكابتن للشخص رقم ${candidatePersonId} إلى نشط.`, { exact: true }).waitFor();

  await openOperatorSection(page,'دفتر الأستاذ');
  await page.getByText('حسابات دفتر الأستاذ', { exact: true }).waitFor();
  await page.getByText('شحن محفظة', { exact: true }).first().waitFor();
  await page.getByRole('link',{name:'إدارة سياسة العمولة'}).waitFor();
  await page.getByText('طلبات مكتملة بانتظار التسوية', { exact: true }).waitFor();
  await openOperatorSection(page,'السياسات');
  await page.getByLabel('متجر العمولة').click();
  await page.locator('.ant-select-item-option-content').filter({hasText:new RegExp('#'+pubStoreId+'$')}).click();
  const commissionWrites = [];
  page.on('request', request => {
   if (request.method() === 'PUT' && /\/operator\/stores\/[^/]+\/commission-policy$/.test(new URL(request.url()).pathname)) {
    commissionWrites.push({ path: new URL(request.url()).pathname, body: request.postDataJSON() });
   }
  });
  const commissionRate = page.locator('#commission-bps');
  const saveCommission = page.getByRole('button', { name: 'حفظ العمولة',exact:true });
  for (const rate of ['500.5','5001','1e3','']) {
   await commissionRate.fill(rate);
   assert.equal(await saveCommission.isDisabled(),true);
   assert.deepEqual(commissionWrites,[]);
  }
  for (const [input,rate] of [['٠',0],['٥٠٠',500]]) {
   await commissionRate.fill(input);
   await saveCommission.click();
   const saved = page.waitForResponse(response => response.url() === url+'/operator/stores/'+pubStoreId+'/commission-policy' && response.request().method() === 'PUT');
   await page.getByRole('button',{name:'تأكيد النشر',exact:true}).click();
   assert.equal((await saved).status(),200);
   await page.getByText('العمولة الحالية · '+(rate/100).toFixed(2)+'%',{exact:true}).waitFor();
  }
  assert.equal(commissionWrites.length,2);
  assert.deepEqual(commissionWrites.map(w=>w.body.commissionBps),[0,500]);
  assert.ok(commissionWrites.every(w=>w.path==='/operator/stores/'+pubStoreId+'/commission-policy'&&typeof w.body.requestId==='string'&&Number.isSafeInteger(w.body.revision)));
  console.log('PASS Operator policy permission, exact rates and explicit publication');
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
  await operatorLogout(page);
  await page.getByRole('button', { name: 'دخول' }).waitFor();
 } finally {
  try { await coverage.finishAll(); } finally { await browser.close(); }
 }
}

verify().catch((error) => {
 console.error('Operator browser check failed', error.stack || error);
 process.exitCode = 1;
});
