const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const fs=require('fs');const assert=require('assert/strict');
(async()=>{
const fixture=process.argv[2]==='--fixture'?JSON.parse(fs.readFileSync(0,'utf8')):null;
const root=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
if(!fixture&&(!root||!/^\d+$/.test(port)))throw new Error('Synthetic preview configuration required');
const origin=role=>fixture?.[0]||'http://'+role+'.localhost:'+port;
const title='مشكلة اختبار الدعم '+require('crypto').randomUUID();
const coverage=new BrowserCoverage();
const browser=await launchBrowser();
try{
const login=async(role)=>{
 const page=await browser.newPage({viewport:{width:390,height:844},timezoneId:'America/New_York'});
 const [email,password]=fixture?fixture[role==='customer'?1:2]:fs.readFileSync(root+'/'+role+'.txt','utf8').trim().split('\n');
 if(fixture){
  await serveFixtureRole(page,origin(role),role);
  await coverage.start(page,role,origin(role));
 }
 await page.goto(origin(role)+(role==='customer'?'/?account=1':''));
 await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
 await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
 await page.getByText('دخول',{exact:true}).click();
 if(role==='customer')await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
 return page;
};
const buyer=await login('customer');const op=await login('operator');
const request=buyer.context().request;
const response=await request.get(origin('customer')+'/orders/page?state=all');
assert.equal(response.status(),200);
const orders=await response.json();assert.ok(orders.items.length,'synthetic Customer needs an order');
const order=fixture?orders.items.find(item=>item.id===fixture[3]):orders.items[0];
assert.ok(order,'Expected synthetic order for the signed-in Customer');
await coverage.checkpoint(buyer);await buyer.goto(origin('customer')+'/?order='+order.id);
await buyer.getByText('التواصل مع دعم الطلب',{exact:true}).click();
await buyer.getByText('حالة دعم للطلب '+order.id,{exact:true}).waitFor();
await buyer.getByText('متجر رقم '+order.storeId+' · ',{exact:false}).waitFor();
await buyer.getByText(order.items[0].title+' · '+order.items[0].unit,{exact:true}).first().waitFor();
await buyer.getByLabel('عنوان المشكلة',{exact:true}).fill(title);
await buyer.getByLabel('وصف المشكلة',{exact:true}).fill('سطر أول\nسطر ثان');
await buyer.getByText('أدخل نصًا دون فواصل أسطر أو محارف غير صالحة، حتى 1000 حرف.',{exact:true}).waitFor();
assert.equal(await buyer.getByRole('button',{name:'إرسال الحالة',exact:true}).isDisabled(),true);
await buyer.getByLabel('وصف المشكلة',{exact:true}).fill('وصف اختبار الدعم المحلي');
await buyer.getByRole('button',{name:'عرض إيصال الطلب',exact:true}).click();
await buyer.getByText('التواصل مع دعم الطلب',{exact:true}).click();
await buyer.getByLabel('عنوان المشكلة',{exact:true}).waitFor();
assert.equal(await buyer.getByLabel('عنوان المشكلة',{exact:true}).inputValue(),title);
assert.equal(await buyer.getByLabel('وصف المشكلة',{exact:true}).inputValue(),'وصف اختبار الدعم المحلي');
assert.equal(await buyer.getByRole('button',{name:'إرسال الحالة',exact:true}).isEnabled(),true);
let createKey,createCalls=0;
await buyer.route('**/me/support/cases',async route=>{
 if(route.request().method()!=='POST')return route.continue();
 createCalls++;
 const key=route.request().postDataJSON().requestId;
 if(createCalls===1){
  createKey=key;
  assert.equal((await route.fetch()).status(),200);
  return route.abort();
 }
 assert.equal(key,createKey);
 return route.continue();
});
await buyer.getByText('إرسال الحالة',{exact:true}).click();
await buyer.getByText('لم يتأكد الإرسال. أعد محاولة الطلب نفسه.',{exact:true}).waitFor();
await buyer.getByText('إعادة محاولة الإرسال',{exact:true}).click();
await buyer.getByText('سُجّلت حالة الدعم.',{exact:true}).waitFor();
await openOperatorSection(op,'دعم الطلبات');
assert.equal(await op.getByRole('button',{name:'الحالات المفتوحة',exact:true}).getAttribute('aria-pressed'),'true');
const caseRow=op.locator('.operator-case-row').filter({has:op.getByText(title,{exact:true})});
await caseRow.getByText('طلب #'+order.id,{exact:true}).waitFor();
await caseRow.getByRole('button',{name:'عرض التفاصيل',exact:true}).click();
await op.getByRole('heading',{name:title+' · طلب '+order.id,exact:true}).waitFor();
await op.getByText('لا توجد ملاحظات داخلية.',{exact:true}).waitFor();
const noteInput=op.getByRole('textbox',{name:'ملاحظة داخلية',exact:true});
let noteKey,noteCalls=0;
await op.route('**/operator/support/cases/*/notes',async route=>{
 if(route.request().method()!=='POST')return route.continue();
 noteCalls++;
 const key=route.request().postDataJSON().requestId;
 if(noteCalls===1){noteKey=key;assert.equal((await route.fetch()).status(),200);return route.abort();}
 assert.equal(key,noteKey);return route.continue();
});
await noteInput.fill('سطر أول\nسطر ثان');
await op.getByText('أدخل نصًا دون فواصل أسطر أو محارف غير صالحة، حتى 1000 حرف.',{exact:true}).waitFor();
assert.equal(await op.getByRole('button',{name:'حفظ ملاحظة داخلية',exact:true}).isDisabled(),true);
await noteInput.fill('');
await noteInput.click();
await noteInput.pressSequentially('ملاحظة تحقيق خاصة');
assert.equal(await noteInput.inputValue(),'ملاحظة تحقيق خاصة','the note draft must remain in the selected case');
await op.getByRole('button',{name:'حفظ ملاحظة داخلية',exact:true}).click();
await op.getByText('لم يتأكد التسجيل. أعد محاولة الملاحظة نفسها.',{exact:true}).waitFor();
await op.getByText('إعادة محاولة الملاحظة',{exact:true}).click();
await op.getByText('سُجّلت الملاحظة الداخلية.',{exact:true}).waitFor();
await op.getByText('ملاحظة تحقيق خاصة',{exact:true}).waitFor();
await op.getByLabel('الرد',{exact:true}).fill('رد المشغل للاختبار');
let replyKey,replyCalls=0;
await op.route('**/operator/support/cases/*/replies',async route=>{
 replyCalls++;
 const key=route.request().postDataJSON().requestId;
 if(replyCalls===1){
  replyKey=key;
  assert.equal((await route.fetch()).status(),200);
  return route.abort();
 }
 assert.equal(key,replyKey);
 return route.continue();
});
await op.getByText('إرسال الرد',{exact:true}).click();
await op.getByText('لم يتأكد الإرسال. أعد محاولة الرد نفسه.',{exact:true}).waitFor();
await op.getByText('إعادة محاولة الرد',{exact:true}).click();
await op.getByText('سُجّل الرد.',{exact:true}).waitFor();
if(process.env.BTHWANI_BROWSER_SCREENSHOT){
 await op.locator('.ant-card').filter({hasText:'التصعيد الداخلي'}).last().screenshot({path:process.env.BTHWANI_BROWSER_SCREENSHOT});
}
await op.getByLabel('سبب التصعيد',{exact:true}).fill('تصعيد داخلي للاختبار');
let escalationKey,escalationCalls=0;
await op.route('**/operator/support/cases/*/escalation',async route=>{
 if(route.request().method()!=='POST')return route.continue();
 escalationCalls++;
 const key=route.request().postDataJSON().requestId;
 if(escalationCalls===1){escalationKey=key;assert.equal((await route.fetch()).status(),200);return route.abort();}
 assert.equal(key,escalationKey);return route.continue();
});
await op.getByText('تصعيد الحالة',{exact:true}).click();
await op.getByText('لم يتأكد التسجيل. أعد محاولة التصعيد نفسه.',{exact:true}).waitFor();
await op.getByText('إعادة محاولة التصعيد',{exact:true}).click();
await op.getByText('سُجّل التصعيد الداخلي.',{exact:true}).waitFor();
assert.equal(escalationCalls,2);
await op.getByLabel('سبب الحل',{exact:true}).fill('تم توضيح حالة الطلب للعميل');
await op.getByText('حل الحالة',{exact:true}).click();
await op.getByText('حل الحالة وإيقاف الردود؟',{exact:true}).waitFor();
let resolutionCalls=0;
await op.route('**/operator/support/cases/*/resolve',async route=>{
 resolutionCalls++;
 assert.equal(route.request().postDataJSON().explanation,'تم توضيح حالة الطلب للعميل');
 assert.equal((await route.fetch()).status(),200);
 return route.abort();
});
const countRead=op.waitForResponse(r=>new URL(r.url()).pathname==='/operator/support/cases'&&
 new URL(r.url()).searchParams.get('state')==='open'&&r.status()===200);
await op.locator('.ant-popconfirm-buttons button').last().click();
await op.getByText('سبب الحل · تم توضيح حالة الطلب للعميل',{exact:true}).waitFor();
const openCases=await (await countRead).json();
const expectedBadge=openCases.more?openCases.items.length+'+':String(openCases.items.length);
await op.waitForFunction(expected=>{
 const button=document.querySelector('button[aria-label="حالات الدعم"]');
 const badge=button?.parentElement?.querySelector('.ant-badge-count');
 return expected==='0'?!badge:badge?.textContent.trim()===expected;
},expectedBadge);
assert.equal(resolutionCalls,1);
await buyer.getByText('تحديث إشعارات الدعم',{exact:true}).click();
const notification=buyer.getByText(new RegExp('تم حل الحالة · حالة [0-9]+')).first();
await notification.waitFor();
let releaseAccess,accessStarted;
const accessHeld=new Promise(resolve=>{accessStarted=resolve});
const release=new Promise(resolve=>{releaseAccess=resolve});
let staleAcknowledgments=0;
const countStale=request=>{if(request.method()==='POST'&&/\/me\/support\/notifications\/\d+\/read$/.test(new URL(request.url()).pathname))staleAcknowledgments++};
buyer.on('request',countStale);
const caseAccess=u=>/^\/me\/support\/cases\/[0-9]+$/.test(u.pathname);
await buyer.route(caseAccess,async route=>{
 const response=await route.fetch();assert.equal(response.status(),200);accessStarted();
 await release;await route.fulfill({response});
},{times:1});
await notification.click();await accessHeld;
await buyer.getByText('العودة إلى المتاجر',{exact:true}).click();
await buyer.getByLabel('البحث في المتاجر').waitFor();
const accessFinished=buyer.waitForEvent('requestfinished',{predicate:r=>caseAccess(new URL(r.url()))});
releaseAccess();await accessFinished;
assert.equal(await buyer.getByTestId('customer-support').count(),0);
assert.equal(staleAcknowledgments,0);
buyer.off('request',countStale);
await buyer.getByRole('button',{name:'حسابي',exact:true}).click();
await buyer.getByRole('button',{name:'دعم الطلبات والإشعارات',exact:true}).click();
await notification.waitFor();
let readCalls=0;
await buyer.route('**/me/support/notifications/*/read',async route=>{
 readCalls++;
 assert.equal((await route.fetch()).status(),200);
 return route.abort();
},{times:1});
await notification.click();
await buyer.getByText('سبب الحل · تم توضيح حالة الطلب للعميل',{exact:true}).waitFor();
await buyer.getByText('تعذّر تأكيد قراءة الإشعار. حدّث الإشعارات للتحقق.',{exact:true}).waitFor();
await notification.waitFor({state:'detached'});
assert.equal(readCalls,1);
await buyer.getByText('سجل إشعارات الدعم',{exact:true}).click();
const readHistory=buyer.getByText(new RegExp('تم حل الحالة · حالة [0-9]+ · مقروء')).first();
await readHistory.waitFor();
await readHistory.click();
await buyer.getByText('سبب الحل · تم توضيح حالة الطلب للعميل',{exact:true}).waitFor();

await buyer.getByText('تحديث حالات الدعم',{exact:true}).click();
await buyer.getByText('رد المشغل للاختبار',{exact:true}).waitFor();
await buyer.getByText('سبب الحل · تم توضيح حالة الطلب للعميل',{exact:true}).waitFor();
const resolvedSubject=buyer.getByTestId('customer-support').getByText(title,{exact:true});
await resolvedSubject.waitFor();
await resolvedSubject.locator('..').getByText('محلولة',{exact:true}).waitFor();
assert.equal(createCalls,2);assert.equal(replyCalls,2);assert.equal(noteCalls,2);
assert.equal(await buyer.getByText('تصعيد داخلي للاختبار',{exact:true}).count(),0);
assert.equal(await buyer.getByText('ملاحظة تحقيق خاصة',{exact:true}).count(),0);
assert.equal(await buyer.getByLabel('ملاحظة داخلية',{exact:true}).count(),0);
await op.getByRole('button',{name:'العودة إلى الحالات',exact:true}).click();
await op.getByRole('button',{name:'جميع الحالات',exact:true}).click();
await op.getByText('الحالات المفتوحة',{exact:true}).click();
await op.getByText('الحالات المصعّدة',{exact:true}).click();
await op.getByText('الحالات المحلولة',{exact:true}).click();

const caseLabel=await caseRow.getByText(/^حالة #[0-9]+$/).innerText();
const id=caseLabel.match(/حالة #([0-9]+)/)[1];
await op.getByLabel('رقم حالة الدعم',{exact:true}).fill(id);
await op.getByText('فتح الحالة بالرقم',{exact:true}).click();
await op.getByText(title+' · طلب '+order.id,{exact:true}).waitFor();
const detailResponse=await op.context().request.get(origin('operator')+'/operator/support/cases/'+id);
assert.equal(detailResponse.status(),200);
const detail=await detailResponse.json();
const expectedTime=await op.evaluate(value=>new Intl.DateTimeFormat('ar-YE',{
 calendar:'gregory',timeZone:'Asia/Aden',year:'numeric',month:'short',day:'numeric',hour:'numeric',minute:'2-digit'
}).format(new Date(value)),detail.items[0].createdAt);
await op.getByText(expectedTime,{exact:true}).first().waitFor();
await buyer.getByText('العودة إلى المتاجر',{exact:true}).click();
await buyer.getByRole('button',{name:'حسابي',exact:true}).click();
await buyer.getByRole('button',{name:'دعم الطلبات والإشعارات',exact:true}).click();
await buyer.getByText('سجل إشعارات الدعم',{exact:true}).waitFor();
await buyer.getByRole('button',{name:'حالات الدعم',exact:true}).click();
const caseSearch=buyer.getByLabel('البحث في حالات الصفحة',{exact:true});
await caseSearch.fill('لا توجد حالة بهذا العنوان');
await buyer.getByText('لا توجد حالات مطابقة في هذه الصفحة.',{exact:true}).waitFor();
await caseSearch.fill(title);
await buyer.getByRole('button',{name:new RegExp(title)}).waitFor();
await buyer.getByRole('button',{name:'مسح بحث الدعم',exact:true}).click();
assert.equal(await caseSearch.inputValue(),'');
await buyer.getByText('سجل إشعارات الدعم',{exact:true}).click();
await buyer.getByText('العودة إلى المتاجر',{exact:true}).click();

// Backgrounding must discard the displayed case until a fresh authorized
// read succeeds. A denied read also clears the in-memory draft.
const draftTitle='حالة لاستعادة المسودة '+require('crypto').randomUUID();
const draftCaseResponse=await request.post(origin('customer')+'/me/support/cases',{
 headers:{Origin:origin('customer')},data:{orderId:order.id,requestId:require('crypto').randomUUID(),
  subject:draftTitle,body:'وصف الحالة المفتوحة'}
});
assert.equal(draftCaseResponse.status(),200);
const draftCase=await draftCaseResponse.json();
await buyer.getByRole('button',{name:'حسابي',exact:true}).click();
await buyer.getByRole('button',{name:'دعم الطلبات والإشعارات',exact:true}).click();
await buyer.getByRole('button',{name:new RegExp(draftTitle)}).click();
const replyDraft=buyer.getByLabel('الرد',{exact:true});
await replyDraft.fill('مسودة رد خاصة');
const visibility=state=>buyer.evaluate(value=>{
 Object.defineProperty(document,'visibilityState',{configurable:true,value});
 document.dispatchEvent(new Event('visibilitychange'));
},state);
const draftAccess=u=>u.pathname==='/me/support/cases/'+draftCase.id;
await visibility('hidden');await replyDraft.waitFor({state:'detached'});
let releaseDraft,startedDraft;
const draftStarted=new Promise(resolve=>{startedDraft=resolve});
const draftHeld=new Promise(resolve=>{releaseDraft=resolve});
await buyer.route(draftAccess,async route=>{
 const response=await route.fetch();assert.equal(response.status(),200);startedDraft();
 await draftHeld;await route.fulfill({response});
},{times:1});
await visibility('visible');await draftStarted;
assert.equal(await replyDraft.count(),0);
releaseDraft();await replyDraft.waitFor();
assert.equal(await replyDraft.inputValue(),'مسودة رد خاصة');
await visibility('hidden');await replyDraft.waitFor({state:'detached'});
await buyer.route(draftAccess,route=>route.fulfill({status:404,json:{code:'not_found'}}),{times:1});
await visibility('visible');
await buyer.getByText('تعذّر تحميل حالات الدعم. أعد المحاولة.',{exact:true}).waitFor();
assert.equal(await replyDraft.count(),0);
await buyer.getByRole('button',{name:'إعادة القراءة',exact:true}).click();
await replyDraft.waitFor();assert.equal(await replyDraft.inputValue(),'');

// An interrupted write keeps its original identity until the user can retry.
await replyDraft.fill('رد محفوظ قبل العودة');
let releaseWrite,startedWrite,writeId,writeCalls=0;
const writeStarted=new Promise(resolve=>{startedWrite=resolve});
const writeHeld=new Promise(resolve=>{releaseWrite=resolve});
await buyer.route(u=>u.pathname==='/me/support/cases/'+draftCase.id+'/replies',async route=>{
 writeCalls++;
 const id=route.request().postDataJSON().requestId;
 if(writeCalls===1){
  writeId=id;const response=await route.fetch();assert.equal(response.status(),200);
  startedWrite();await writeHeld;return route.fulfill({response});
 }
 assert.equal(id,writeId);return route.continue();
});
await buyer.getByRole('button',{name:'إرسال الرد',exact:true}).click();await writeStarted;
await visibility('hidden');await replyDraft.waitFor({state:'detached'});
const resolvedDuringWrite=await op.context().request.post(origin('operator')+'/operator/support/cases/'+draftCase.id+'/resolve',{
 headers:{Origin:origin('operator')},data:{explanation:'تم حل الحالة أثناء استعادة الرد'}
});
assert.equal(resolvedDuringWrite.status(),200);
const writeFinished=buyer.waitForEvent('requestfinished',{predicate:r=>new URL(r.url()).pathname==='/me/support/cases/'+draftCase.id+'/replies'});
releaseWrite();await writeFinished;await visibility('visible');
await buyer.getByRole('button',{name:'إعادة محاولة الإرسال',exact:true}).click();
await buyer.getByText('سُجّل الرد.',{exact:true}).waitFor();
assert.equal(writeCalls,2);
const resumedCase=await (await request.get(origin('customer')+'/me/support/cases/'+draftCase.id)).json();
assert.equal(resumedCase.items.filter(item=>item.body==='رد محفوظ قبل العودة').length,1);
await buyer.getByText('العودة إلى المتاجر',{exact:true}).click();

// Creation drafts also require fresh order ownership after resuming.
await buyer.goto(origin('customer')+'/?supportOrder='+order.id);
const createTitle=buyer.getByLabel('عنوان المشكلة',{exact:true});
const createBody=buyer.getByLabel('وصف المشكلة',{exact:true});
await createTitle.fill('عنوان مسودة خاصة');await createBody.fill('وصف مسودة خاصة');
await visibility('hidden');await createTitle.waitFor({state:'detached'});
let releaseOrder,startedOrder;
const orderStarted=new Promise(resolve=>{startedOrder=resolve});
const orderHeld=new Promise(resolve=>{releaseOrder=resolve});
const orderAccess=u=>u.pathname==='/orders/'+order.id;
await buyer.route(orderAccess,async route=>{
 const response=await route.fetch();assert.equal(response.status(),200);startedOrder();
 await orderHeld;await route.fulfill({response});
},{times:1});
await visibility('visible');await orderStarted;assert.equal(await createTitle.count(),0);
releaseOrder();await createTitle.waitFor();assert.equal(await createTitle.inputValue(),'عنوان مسودة خاصة');
assert.equal(await createBody.inputValue(),'وصف مسودة خاصة');
await visibility('hidden');await createTitle.waitFor({state:'detached'});
await buyer.route(orderAccess,route=>route.fulfill({status:404,json:{code:'not_found'}}),{times:1});
await visibility('visible');
await buyer.getByText('تعذّر تحميل حالات الدعم. أعد المحاولة.',{exact:true}).waitFor();
assert.equal(await createTitle.count(),0);
await buyer.getByRole('button',{name:'إعادة القراءة',exact:true}).click();
await createTitle.waitFor();assert.equal(await createTitle.inputValue(),'');assert.equal(await createBody.inputValue(),'');
await buyer.evaluate(()=>{delete document.visibilityState});
await buyer.getByText('العودة إلى المتاجر',{exact:true}).click();

if(fixture?.[4]){
 await buyer.getByRole('button',{name:'حسابي',exact:true}).click();
 await buyer.getByRole('button',{name:'دعم الطلبات والإشعارات',exact:true}).click();
 await buyer.getByText('سجل إشعارات الدعم',{exact:true}).waitFor();
 await buyer.getByText('سجل إشعارات الدعم',{exact:true}).click();
 await readHistory.waitFor();
 let releaseSwitch,startedSwitch;
 const switchStarted=new Promise(resolve=>{startedSwitch=resolve});
 const switchHeld=new Promise(resolve=>{releaseSwitch=resolve});
 let switchAcknowledgments=0;
 const trackSwitch=request=>{if(request.method()==='POST'&&/\/me\/support\/notifications\/\d+\/read$/.test(new URL(request.url()).pathname))switchAcknowledgments++};
 buyer.on('request',trackSwitch);
 await buyer.route(caseAccess,async route=>{
  const response=await route.fetch();assert.equal(response.status(),200);startedSwitch();
  await switchHeld;await route.fulfill({response});
 },{times:1});
 await readHistory.click();await switchStarted;
 await buyer.getByText('العودة إلى المتاجر',{exact:true}).click();
 await buyer.getByRole('button',{name:'حسابي',exact:true}).click();
 await buyer.getByRole('button',{name:'تسجيل الخروج',exact:true}).click();
 await buyer.getByLabel('البريد الإلكتروني',{exact:true}).fill(fixture[4][0]);
 await buyer.getByLabel('كلمة المرور',{exact:true}).fill(fixture[4][1]);
 await buyer.getByText('دخول',{exact:true}).click();
 await buyer.getByRole('button',{name:'حسابي',exact:true}).waitFor();
 await buyer.getByRole('button',{name:'حسابي',exact:true}).click();
 await buyer.getByRole('button',{name:'دعم الطلبات والإشعارات',exact:true}).click();
 await buyer.getByText('لا توجد إشعارات دعم غير مقروءة.',{exact:true}).waitFor();
 const finished=buyer.waitForEvent('requestfinished',{predicate:r=>caseAccess(new URL(r.url()))});
 releaseSwitch();await finished;
 assert.equal(await buyer.getByText(title,{exact:true}).count(),0);
 assert.equal(switchAcknowledgments,0);
 buyer.off('request',trackSwitch);
}
console.log('PASS authenticated support creation, reply, lost-response retry, resolution and lookup');
}finally{try{await coverage.finishAll()}finally{await browser.close()}}
})().catch(e=>{console.error(e.message.replace(/[^\n]*password[^\n]*/gi,'[redacted]'));process.exitCode=1});
