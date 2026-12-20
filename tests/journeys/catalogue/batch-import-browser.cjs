// Synthetic local preview only. Supply origins and credentials on stdin.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
async function run(){
 const input=JSON.parse(readFileSync(0,'utf8'));
 const fixture=process.argv[2]==='--fixture';
 const [url,merchantCreds,operatorCreds]=fixture?input:[];
 const {origins,merchant,operator}=fixture?{origins:{merchant:url,operator:url},merchant:merchantCreds,operator:operatorCreds}:input;
 const coverage=new BrowserCoverage();
 const browser=await launchBrowser();
 async function login(role,origin,[email,password]){
   const page=await browser.newPage({viewport:{width:1250,height:900}});
   if(fixture){await serveFixtureRole(page,origin,role);await coverage.start(page,role,origin);}
   await page.goto(origin);
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   return page;
  }
 async function request(page,origin,method,path,body){
   const r=await page.request.fetch(origin+path,{method,headers:{Origin:origin},...(body?{data:body}:{})});
   assert.equal(r.status(),200,method+' '+path);return r.json();
  }
 try{
  const m=await login('merchant',origins.merchant,merchant);
  await m.getByRole('button',{name:'نظرة عامة',exact:true}).waitFor();
  const reloadMerchant=async()=>{
   // Save the completed interaction before Chrome replaces its document.
   if(fixture){await coverage.finish(m);await coverage.start(m,'merchant',origins.merchant);}
   await m.reload();
  };
  const name='متجر استيراد تجريبي '+Date.now();
  const store=await request(m,origins.merchant,'POST','/stores',{name,requestId:require('node:crypto').randomUUID()});
  const draft=await request(m,origins.merchant,'GET','/stores/'+store.id+'/draft');
  await request(m,origins.merchant,'PUT','/stores/'+store.id+'/draft',{...draft,city:'عدن',address:'شارع الاختبار',activity:'بقالة',stage:'submitted'});
  const o=await login('operator',origins.operator,operator);
  await o.getByText('مركز العمليات',{exact:true}).first().waitFor();
  const submissions=await request(o,origins.operator,'GET','/operator/store-submissions');
  const sub=submissions.find(v=>v.id===store.id);assert.ok(sub);
  await request(o,origins.operator,'POST','/operator/store-submissions/'+store.id+'/decision',{revision:sub.revision,decision:'publish_direct',note:''});
  await reloadMerchant();
  await openMerchantSection(m,'المنتجات والمخزون',name);
  await m.getByRole('button',{name:'اختيار مستند أصناف',exact:true}).click();
  const chooser=m.waitForEvent('filechooser');
  await m.getByRole('button',{name:'اختيار ملف الأصناف',exact:true}).click();
  await (await chooser).setFiles({name:'catalog.csv',mimeType:'text/csv',buffer:Buffer.from(
   'title,unit,priceMinor,currency,stockQty,available\nخبز تجريبي,رغيف,250,YER,10,true\nحليب تجريبي,عبوة,500,YER,4,false\nصنف مرفوض,حبة,100,YER,1,true\nتمر تجريبي,حبة,300,YER,5,true\n')});
  let writes=0;
  const identities=[];
  await m.route('**/stores/'+store.id+'/items',async route=>{
   if(route.request().method()!=='POST'){await route.continue();return;}
   writes++;
   identities.push(route.request().postDataJSON().requestId);
   if(writes===2){
    const committed=await route.fetch();
    assert.equal(committed.status(),200);
    await route.abort('failed');
   }else if(writes===4){await route.fulfill({status:400,contentType:'application/json',body:'{}'});}
   else await route.continue();
  });
  await m.getByRole('button',{name:'تحديد جميع الصفوف',exact:true}).click();
  await m.getByRole('button',{name:'إضافة الأصناف المحددة',exact:true}).click();
  await m.getByText('تعذر تأكيد الصف التالي. أعد تأكيد الدفعة بالبيانات نفسها قبل المتابعة.',{exact:true}).waitFor();
  await reloadMerchant();
  await openMerchantSection(m,'المنتجات والمخزون',name);
  await m.getByRole('button',{name:'اختيار مستند أصناف',exact:true}).click();
  await m.getByText('توجد دفعة محفوظة للاستئناف من الصف التالي.',{exact:true}).waitFor();
  await m.getByRole('button',{name:'إعادة تأكيد المتبقي',exact:true}).click();
  await m.getByRole('button',{name:'تجاوز الصف المرفوض',exact:true}).click();
  await reloadMerchant();
  await openMerchantSection(m,'المنتجات والمخزون',name);
  await m.getByRole('button',{name:'اختيار مستند أصناف',exact:true}).click();
  await m.getByText(/تم التجاوز · صنف مرفوض/).waitFor();
  await m.getByRole('button',{name:'إعادة تأكيد المتبقي',exact:true}).click();
  await m.getByText('انتهت الدفعة مع تجاوز الصفوف المرفوضة.',{exact:true}).waitFor();
  assert.equal(writes,5);
  assert.equal(identities[1],identities[2]);
  const items=await request(m,origins.merchant,'GET','/stores/'+store.id+'/items');
  assert.equal(items.filter(i=>i.title==='صنف مرفوض').length,0);
  assert.equal(items.filter(i=>i.title==='تمر تجريبي').length,1);
  assert.equal(items.filter(i=>i.title==='خبز تجريبي'&&i.priceMinor===250&&i.stockQty===10).length,1);
  assert.equal(items.filter(i=>i.title==='حليب تجريبي'&&i.priceMinor===500&&i.stockQty===4&&!i.available).length,1);
  // A new import must review existing and in-file matches before creating offers.
  await m.getByRole('button',{name:'إغلاق استيراد المستند',exact:true}).click();
  await m.getByRole('button',{name:'اختيار مستند أصناف',exact:true}).click();
  const duplicateChooser=m.waitForEvent('filechooser');
  await m.getByRole('button',{name:'اختيار ملف الأصناف',exact:true}).click();
  await (await duplicateChooser).setFiles({name:'matches.csv',mimeType:'text/csv',buffer:Buffer.from(
   'title,unit,priceMinor,currency,stockQty\nخبز تجريبي,رغيف,250,YER,1\nخبز تجريبي,رغيف,250,YER,2\n')});
  await m.getByRole('button',{name:'تحديد جميع الصفوف',exact:true}).click();
  const add=m.getByRole('button',{name:'إضافة الأصناف المحددة',exact:true});
  assert.equal(await add.isDisabled(),true);
  const review=m.getByRole('button',{name:'تأكيد إنشاء صنف مستقل',exact:true});
  assert.equal(await review.count(),2);
  await review.nth(0).click();await review.nth(0).click();
  assert.equal(await add.isEnabled(),true);
  await m.getByRole('button',{name:/^2 — خبز تجريبي/}).click();
  assert.equal(await add.isDisabled(),true);
  await m.getByRole('button',{name:'تأكيد إنشاء صنف مستقل',exact:true}).click();
  assert.equal(await add.isEnabled(),true);
  await m.getByRole('button',{name:'إغلاق استيراد المستند',exact:true}).click();
  assert.equal(writes,5);
  // Barcode preflight distinguishes a failed lookup from an unused code.
  const existing=items.find(i=>i.title==='خبز تجريبي');
  await request(m,origins.merchant,'PUT','/stores/'+store.id+'/items/'+existing.id+'/gtin',
   {expected:'',gtin:'05901234123457'});
  await m.getByRole('button',{name:'اختيار مستند أصناف',exact:true}).click();
  const barcodeChooser=m.waitForEvent('filechooser');
  await m.getByRole('button',{name:'اختيار ملف الأصناف',exact:true}).click();
  await (await barcodeChooser).setFiles({name:'barcodes.csv',mimeType:'text/csv',buffer:Buffer.from(
   'title,unit,priceMinor,currency,stockQty,gtin\nخبز مطابق,رغيف,250,YER,1,5901234123457\nصنف باركود جديد,حبة,100,YER,2,012345678905\n')});
  let failedLookup=false;
  await m.route('**/stores/'+store.id+'/gtin/*',async route=>{
   if(!failedLookup){failedLookup=true;await route.fulfill({status:503,body:'{}'});}
   else await route.continue();
  });
  await m.getByRole('button',{name:'فحص الباركودات في المتجر',exact:true}).click();
  await m.getByText('تعذّر الفحص. أعد المحاولة.',{exact:true}).waitFor();
  await m.getByRole('button',{name:'فحص الباركودات في المتجر',exact:true}).click();
  await m.getByText('الباركود مرتبط بأصناف موجودة. راجعها قبل إنشاء صنف جديد.',{exact:true}).waitFor();
  assert.equal(await m.getByRole('button',{name:/^1 — خبز مطابق/}).isDisabled(),true);
  await m.getByRole('button',{name:/^2 — صنف باركود جديد/}).click();
  await m.getByRole('button',{name:'تعبئة نموذج صنف واحد',exact:true}).click();
  await m.getByRole('button',{name:'تأكيد تعبئة النموذج',exact:true}).click();
  await m.getByRole('button',{name:'إضافة منتج',exact:true}).click();
  await m.getByRole('button',{name:'حفظ الباركود',exact:true}).waitFor();
  assert.equal(await m.getByLabel('باركود المنتج').inputValue(),'00012345678905');
  await m.getByRole('button',{name:'حفظ الباركود',exact:true}).click();
  await m.getByText('حُفظ الباركود.',{exact:true}).waitFor();
  await m.getByRole('button',{name:'إغلاق',exact:true}).click();
  await m.unroute('**/stores/'+store.id+'/gtin/*');
  await m.getByRole('button',{name:'تحضير تصدير الكتالوج',exact:true}).click();
  const download=m.waitForEvent('download');
  await m.getByRole('button',{name:'تنزيل أو مشاركة الملف 1 من 1',exact:true}).click();
  const stream=await (await download).createReadStream();
  const parts=[];for await(const part of stream)parts.push(part);
  const csv=Buffer.concat(parts).toString('utf8');
  assert.ok(csv.includes('title,unit,priceMinor,currency,stockQty,available'));
  assert.ok(csv.includes('500,YER,4,false'));
  await m.getByRole('button',{name:'تضمين الباركودات',exact:true}).click();
  await m.getByRole('button',{name:'تحضير تصدير الكتالوج',exact:true}).click();
  await m.route('**/stores/'+store.id+'/items/*/gtin',route=>route.fulfill({status:503,body:'{}'}));
  await m.getByRole('button',{name:'تنزيل أو مشاركة الملف 1 من 1',exact:true}).click();
  await m.getByText(/تعذر التصدير/).waitFor();
  await m.unroute('**/stores/'+store.id+'/items/*/gtin');
  await m.getByRole('button',{name:'تحضير تصدير الكتالوج',exact:true}).click();
  const barcodeDownload=m.waitForEvent('download');
  await m.getByRole('button',{name:'تنزيل أو مشاركة الملف 1 من 1',exact:true}).click();
  const barcodeParts=[];
  for await(const part of await (await barcodeDownload).createReadStream())barcodeParts.push(part);
  const barcodeCSV=Buffer.concat(barcodeParts).toString('utf8');
  assert.ok(barcodeCSV.includes('available,gtin'));
  assert.ok(barcodeCSV.includes('05901234123457'));
  assert.ok(barcodeCSV.includes('00012345678905'));
  await m.getByRole('button',{name:'تضمين الباركودات مفعّل',exact:true}).click();
  // Populate a second page using the same authorized Store API.
  let last;
  for(let n=1;n<=21;n++){
   last=await request(m,origins.merchant,'POST','/stores/'+store.id+'/items',{
    requestId:require('node:crypto').randomUUID(),title:'صنف اختبار '+n,unit:'حبة',
    priceMinor:100,currency:'YER',stockQty:2,available:true
   });
  }
  await request(m,origins.merchant,'PUT','/stores/'+store.id+'/items/'+last.id+'/gtin',
   {expected:'',gtin:'04006381333931'});
  await reloadMerchant();
  await openMerchantSection(m,'المنتجات والمخزون',name);
  await m.getByText('الصفحة 1 من 2',{exact:true}).waitFor();
  await m.getByRole('button',{name:'الصفحة التالية',exact:true}).click();
  await m.getByText('الصفحة 2 من 2',{exact:true}).waitFor();
  await m.getByLabel('البحث في الكتالوج').fill('صنف اختبار 21');
  if(process.env.BTHWANI_CATALOG_SCREENSHOT){await m.getByLabel('البحث في الكتالوج').scrollIntoViewIfNeeded();await m.screenshot({path:process.env.BTHWANI_CATALOG_SCREENSHOT});}
  const actions=m.getByRole('button',{name:'إجراءات إضافية — صنف اختبار 21',exact:true});
  await actions.click();
  await m.getByRole('button',{name:'إدارة الباركود',exact:true}).waitFor();
  await actions.click();
  assert.equal(await m.getByRole('button',{name:'إدارة الباركود',exact:true}).count(),0);
  await m.getByRole('button',{name:'تحرير العرض — صنف اختبار 21',exact:true}).click();
  assert.equal(await m.getByLabel('البحث في الكتالوج').isDisabled(),true);
  await m.getByRole('button',{name:'إلغاء التحرير',exact:true}).click();
  await m.getByRole('button',{name:'مسح البحث',exact:true}).click();
  await m.getByRole('button',{name:'البحث بباركود المنتج',exact:true}).click();
  await m.getByLabel('باركود المنتج').fill('4006381333931');
  await m.getByRole('button',{name:'بحث في المتجر',exact:true}).click();
  await m.getByRole('button',{name:'عرض مخزون صنف اختبار 21',exact:true}).click();
  await m.getByText('الصفحة 2 من 2',{exact:true}).waitFor();
  console.log('PASS catalogue import, recovery, export and paged navigation');
 }finally{try{if(fixture)await coverage.finishAll()}finally{await browser.close()}}
}
run().catch(e=>{console.error(e);process.exitCode=1});
