const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {randomUUID}=require('node:crypto');
const {readFileSync,mkdirSync}=require('node:fs');
const nodePath=require('node:path');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {default:AxeBuilder}=require('@axe-core/playwright');

async function accessibility(page, state){
 const panel=page.getByTestId('customer-enterprise');
 await panel.waitFor();
 const result=await new AxeBuilder({page}).include('[data-testid="customer-enterprise"]')
  .withTags(['wcag2a','wcag2aa','wcag21a','wcag21aa','wcag22aa']).analyze();
 if(result.violations.length&&process.env.BTHWANI_ENTERPRISE_SCREENSHOT_DIR){
  const directory=process.env.BTHWANI_ENTERPRISE_SCREENSHOT_DIR;
  mkdirSync(directory,{recursive:true});
  await page.screenshot({path:nodePath.join(directory,`axe-${state.replaceAll(' ','-')}.png`),fullPage:true});
 }
 assert.deepEqual(result.violations.map(v=>({
  state,id:v.id,nodes:v.nodes.map(n=>({target:n.target,html:n.html,summary:n.failureSummary})),
 })),[]);
 console.log('PASS Customer enterprise WCAG 2.2 AA',state);
}

// The owning qualification seeds an active synthetic policy requiring a PDF.
// Both pages use the real Customer bundle and independent authenticated cookies.
(async()=>{
 const [url,customer,operator,policy]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 assert.ok(policy.active&&policy.requiredDocumentKinds.length);
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 try{
  const login=async(credentials)=>{
   const context=await browser.newContext({viewport:{width:390,height:844}});
   const page=await context.newPage();
   await serveFixtureRole(page,url,'customer');
   await coverage.start(page,'customer',url);
   await page.goto(`${url}/?enterprise=1`);
   await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
   await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
   return page;
  };
  const buyer=await login(customer),admin=await login(operator);
  const screenshot=async name=>{
   const directory=process.env.BTHWANI_ENTERPRISE_SCREENSHOT_DIR;
   if(directory){
    mkdirSync(directory,{recursive:true});
    await buyer.screenshot({path:nodePath.join(directory,`${name}.png`),fullPage:true});
   }
  };
  const api=buyer.context().request,operatorApi=admin.context().request;
  const path='/logistics/service-requests';
  const description=`اختبار خدمة مؤسسية ${randomUUID()}`;
  const fill=async({open=true,text=description}={})=>{
   if(open)await buyer.getByRole('button',{name:'طلب خدمة جديدة',exact:true}).click();
   await buyer.getByRole('button',{name:policy.name,exact:true}).click();
   await buyer.getByLabel('وصف الخدمة المطلوبة',{exact:true}).fill(text);
   if(policy.requiresLocations){
    for(const [label,address,lat,lng] of [['الاستلام','شارع الاستلام','15.3','44.2'],['التسليم','شارع التسليم','15.4','44.3']]){
     await buyer.getByLabel(`عنوان ${label}`,{exact:true}).fill(address);
     await buyer.getByLabel(`خط عرض ${label}`,{exact:true}).fill(lat);
     await buyer.getByLabel(`خط طول ${label}`,{exact:true}).fill(lng);
    }
   }
  };
  await buyer.getByRole('button',{name:'طلب خدمة جديدة',exact:true}).waitFor();
  await accessibility(buyer,'request list');
  await screenshot('list');
  await fill();
  await accessibility(buyer,'create form');
  await screenshot('create');
  let createBody,request,intercepted=false;
  await buyer.route(u=>u.pathname===path,async route=>{
   if(route.request().method()!=='POST'||intercepted)return route.fallback();
   intercepted=true;
   createBody=route.request().postDataJSON();
   const response=await route.fetch();
   assert.equal(response.status(),200);
   request=await response.json();
   await route.abort();
  });
  await buyer.getByRole('button',{name:'إرسال طلب الخدمة',exact:true}).click();
  await buyer.getByText('لم يتأكد تسجيل الطلب. أعد التحقق أو أعد محاولة الطلب نفسه.',{exact:true}).waitFor();
  assert.ok(request&&createBody.requestId);
  // Reload removes in-memory drafts. The UUID lookup recovers the committed
  // request without persisting the description or the location on the device.
  await coverage.checkpoint(buyer);await buyer.reload();
  await buyer.getByText('تم استرداد الطلب المسجّل.',{exact:true}).waitFor();
  await buyer.getByText(`طلب الخدمة #${request.id}`,{exact:true}).waitFor();
  await accessibility(buyer,'request details');
  const lookup=await api.get(`${url+path}/by-request/${createBody.requestId}`);
  assert.equal(lookup.status(),200);
  assert.equal((await lookup.json()).id,request.id);
  assert.equal((await operatorApi.get(`${url+path}/${request.id}`)).status(),404);

  const pdf=Buffer.from('%PDF-1.7\nsynthetic test document\n%%EOF');
  const kind=policy.requiredDocumentKinds[0];
  const uploadPath=`${path}/${request.id}/documents`;
  let uploadBody,uploadCount=0;
  await buyer.route(u=>u.pathname===uploadPath,async route=>{
   if(route.request().method()!=='POST')return route.continue();
   const body=route.request().postDataJSON();
   uploadCount++;
   if(uploadCount===1){
    uploadBody=body;assert.equal((await route.fetch()).status(),200);return route.abort();
   }
   assert.deepEqual(body,uploadBody);
   if(uploadCount===2)return route.fulfill({status:429,json:{error:'rate limited'}});
   return route.continue();
  });
  const chooser=buyer.waitForEvent('filechooser');
  await buyer.getByRole('button',{name:'إرفاق مستند PDF',exact:true}).first().click();
  await (await chooser).setFiles({name:'fixture.pdf',mimeType:'application/pdf',buffer:pdf});
  await buyer.getByText('لم يتأكد رفع المستند. أعد المحاولة بالملف الأصلي.',{exact:true}).waitFor();
  // Reload discards the in-memory PDF. A different file must never be sent
  // with the pending UUID, even if it is a valid PDF.
  await coverage.checkpoint(buyer);await buyer.reload();
  const changedChooser=buyer.waitForEvent('filechooser');
  await buyer.getByRole('button',{name:'إعادة محاولة رفع المستند',exact:true}).click();
  await (await changedChooser).setFiles({name:'changed.pdf',mimeType:'application/pdf',
   buffer:Buffer.from('%PDF-1.7\nchanged synthetic document\n%%EOF')});
  await buyer.getByText('يختلف الملف عن محاولة الرفع الأصلية. اختر ملف PDF الأصلي.',{exact:true}).waitFor();
  assert.equal(uploadCount,1);
  const originalChooser=buyer.waitForEvent('filechooser');
  await buyer.getByRole('button',{name:'إعادة محاولة رفع المستند',exact:true}).click();
  await (await originalChooser).setFiles({name:'fixture.pdf',mimeType:'application/pdf',buffer:pdf});
  await buyer.getByText('رُفضت إعادة الرفع، وما زالت نتيجة المحاولة السابقة غير مؤكدة. راجع الطلب والمستند الحالي.',{exact:true}).waitFor();
  assert.equal(uploadCount,2);
  await buyer.getByRole('button',{name:'إعادة محاولة رفع المستند',exact:true}).click();
  await buyer.getByText('سُجّل المستند.',{exact:true}).waitFor();
  assert.equal(uploadCount,3);
  let state=await (await api.get(`${url+path}/${request.id}`)).json();
  assert.ok(state.documents.some(d=>d.kind===kind));
  const document=state.documents.find(d=>d.kind===kind);
  const download=buyer.waitForEvent('download');
  await buyer.getByRole('button',{name:'فتح المستند',exact:true}).click();
  assert.equal((await download).suggestedFilename(),'bthwani-service.pdf');
  assert.equal((await operatorApi.get(`${url+path}/${request.id}/documents/${document.id}`)).status(),404);
  // Policies used by the fixture have one required kind.
  assert.equal(policy.requiredDocumentKinds.length,1);
  const quote=await operatorApi.post(`${url}/operator${path}/${request.id}/quote`,{
   headers:{Origin:url},data:{revision:state.revision,requestId:randomUUID(),amountMinor:12500,currency:'YER',
    scope:'نطاق الخدمة التجريبي',expiresAt:new Date(Date.now()+600000).toISOString()},
  });
  assert.equal(quote.status(),200,await quote.text());
  state=await quote.json();
  await buyer.getByRole('button',{name:'العودة إلى الطلبات',exact:true}).click();
  await buyer.getByRole('button',{name:new RegExp(`#${request.id} ·`)}).click();
  await buyer.getByRole('button',{name:'استبدال المستند PDF',exact:true}).click();
  await buyer.getByText('رفع المستند يلغي العرض الحالي. هل تريد المتابعة؟',{exact:true}).waitFor();
  await accessibility(buyer,'document replacement confirmation');
  await screenshot('document-confirmation');
  await buyer.getByRole('button',{name:'رجوع',exact:true}).click();
  await buyer.getByRole('button',{name:'مراجعة قبول العرض',exact:true}).click();
  await accessibility(buyer,'quote acceptance confirmation');
  await screenshot('quote');
  let accepts=0;
  await buyer.route(u=>u.pathname===`${path}/${request.id}/accept-quote`,async route=>{
   accepts++;assert.equal(route.request().postDataJSON().revision,state.revision);
   assert.equal((await route.fetch()).status(),200);await route.abort();
  },{times:1});
  await buyer.getByRole('button',{name:'تأكيد قبول العرض',exact:true}).click();
  await buyer.getByText('تم قبول العرض.',{exact:true}).waitFor();
  assert.equal(accepts,1);
  const accepted=await (await api.get(`${url+path}/${request.id}`)).json();
  assert.equal(accepted.status,'accepted');assert.equal(accepted.acceptedQuoteRevision,state.revision);
  assert.equal(await buyer.getByRole('button',{name:'إلغاء الطلب',exact:true}).count(),0);
  await buyer.getByRole('button',{name:'العودة إلى الطلبات',exact:true}).click();
  await fill();
  let retryBody,retries=0;
  await buyer.route(u=>u.pathname===path,async route=>{
   if(route.request().method()!=='POST')return route.fallback();
   retries++;
   const body=route.request().postDataJSON();
   if(retries===1){retryBody=body;return route.abort()}
   assert.deepEqual(body,retryBody);return route.continue();
  });
  await buyer.getByRole('button',{name:'إرسال طلب الخدمة',exact:true}).click();
  await buyer.getByRole('button',{name:'إعادة محاولة الطلب نفسه',exact:true}).waitFor();
  // A lost response with no server record requires re-entry after reload.
  // Altered content must be rejected before another HTTP request is sent.
  await coverage.checkpoint(buyer);await buyer.reload();
  await fill({open:false,text:`${description} مختلف`});
  await buyer.getByRole('button',{name:'إعادة إرسال الطلب نفسه',exact:true}).click();
  await buyer.getByText('تختلف البيانات عن المحاولة الأصلية. أعد إدخال البيانات الأصلية قبل إعادة الإرسال.',{exact:true}).waitFor();
  assert.equal(retries,1);
  await buyer.getByLabel('وصف الخدمة المطلوبة',{exact:true}).fill(description);
  await buyer.getByRole('button',{name:'إعادة إرسال الطلب نفسه',exact:true}).click();
  await buyer.getByText('سُجّل طلب الخدمة.',{exact:true}).waitFor();
  assert.equal(retries,2);
  const second=await (await api.get(`${url+path}/by-request/${retryBody.requestId}`)).json();
  let rejectedUploads=0;
  await buyer.route(u=>u.pathname===`${path}/${second.id}/documents`,route=>{
   rejectedUploads++;
   return route.fulfill({status:rejectedUploads===1?429:409,json:{error:'rejected'}});
  });
  for(const message of ['تم تجاوز معدل رفع المستندات. حاول لاحقًا.',
   'تغيّر الطلب أو بلغ حد المستندات. حدّث التفاصيل وراجع المرفقات.']){
   const choose=buyer.waitForEvent('filechooser');
   await buyer.getByRole('button',{name:'إرفاق مستند PDF',exact:true}).first().click();
   await (await choose).setFiles({name:'fixture.pdf',mimeType:'application/pdf',buffer:pdf});
   await buyer.getByText(message,{exact:true}).waitFor();
   assert.equal(await buyer.getByRole('button',{name:'إعادة محاولة رفع المستند',exact:true}).count(),0);
  }
  assert.equal(rejectedUploads,2);
  await buyer.getByRole('button',{name:'إلغاء الطلب',exact:true}).click();
  await accessibility(buyer,'cancellation confirmation');
  await screenshot('cancellation');
  await buyer.getByRole('button',{name:'تأكيد إلغاء الطلب',exact:true}).click();
  await buyer.getByText('أُلغي الطلب.',{exact:true}).waitFor();
  // A policy revision changed while the form was open. The rejected
  // attempt must release its key and preserve the draft for explicit review.
  const policyInput={code:`customer_conflict_${randomUUID().replaceAll('-','').slice(0,12)}`,
   revision:0,name:'خدمة مراجعة السياسة',active:true,requiresLocations:false,requiredDocumentKinds:[],
   quoteTerms:'شروط عرض اختبارية',cancellationTerms:'شروط إلغاء اختبارية'};
  const savePolicy=async data=>{
   const response=await operatorApi.put(`${url}/operator/logistics/service-policies`,{headers:{Origin:url},data});
   assert.equal(response.status(),200,await response.text());return response.json();
  };
  const createdPolicy=await savePolicy(policyInput);
  await coverage.checkpoint(buyer);await buyer.reload();
  await buyer.route(u=>u.pathname===path,route=>route.continue());
  await buyer.getByRole('button',{name:'طلب خدمة جديدة',exact:true}).click();
  await buyer.getByRole('button',{name:policyInput.name,exact:true}).click();
  await buyer.getByLabel('وصف الخدمة المطلوبة',{exact:true}).fill(description);
  const updated=await savePolicy({...policyInput,revision:createdPolicy.revision,name:'خدمة مراجعة محدثة'});
  await buyer.getByRole('button',{name:'إرسال طلب الخدمة',exact:true}).click();
  await buyer.getByText('تغيّرت سياسة الخدمة أو لم تعد متاحة. اختر السياسة الحالية وراجع المسودة.',{exact:true}).waitFor();
  assert.equal(await buyer.getByLabel('وصف الخدمة المطلوبة',{exact:true}).inputValue(),description);
  await buyer.getByRole('button',{name:updated.name,exact:true}).click();
  await buyer.getByRole('button',{name:'إرسال طلب الخدمة',exact:true}).click();
  await buyer.getByText('سُجّل طلب الخدمة.',{exact:true}).waitFor();
  console.log('PASS Customer enterprise request, private PDF, lost responses, quote acceptance and cancellation');
 }finally{try{await coverage.finishAll();}finally{await browser.close();}}
})().catch(e=>{console.error(e);process.exitCode=1});
