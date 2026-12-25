const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

(async()=>{
 const [mode,captainOrigin,operatorOrigin,captain,operator,orderId,ungranted,version]=JSON.parse(readFileSync(0,'utf8'));
 for(const origin of [captainOrigin,operatorOrigin])
  assert.match(origin,/^http:\/\/(?:captain\.localhost|operator\.localhost):[0-9]+$/);
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 const login=async(page,[email,password])=>{
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
 };
 try{
  if(mode==='policy'){
   const page=await browser.newPage({viewport:{width:1280,height:800}});
   await serveFixtureRole(page,operatorOrigin,'operator',{gateway:true});
   await coverage.start(page,'operator',operatorOrigin);
   await page.goto(operatorOrigin);await login(page,operator);
   await openOperatorSection(page,'أجور الكباتن');
   await page.getByLabel('الأجر لكل مهمة',{exact:true}).fill('1.50');
   let original,finish;
   const intercepted=new Promise(resolve=>{finish=resolve;});
   await page.route(url=>url.pathname==='/operator/captain-pay-policies',async route=>{
    if(route.request().method()!=='POST'){await route.continue();return;}
    const response=await route.fetch();assert.equal(response.status(),200);
    original=await response.json();await route.abort('failed');finish();
   });
   await page.getByRole('button',{name:'مراجعة الاعتماد',exact:true}).click();
   await page.getByRole('button',{name:'تأكيد الاعتماد',exact:true}).click();
   await Promise.race([intercepted,new Promise((_,reject)=>setTimeout(()=>reject(new Error('Policy POST not intercepted')),15000).unref())]);
   await page.getByText('طلب اعتماد لم تُحسم نتيجته',{exact:true}).waitFor();
   assert.ok(original?.requestId);
   await page.unrouteAll();
   await page.getByRole('button',{name:'استعادة الطلب',exact:true}).click();
   const replay=page.waitForResponse(r=>new URL(r.url()).pathname==='/operator/captain-pay-policies'&&r.request().method()==='POST');
   await page.getByRole('button',{name:'تأكيد الاستعادة',exact:true}).click();
   const response=await replay;assert.equal(response.status(),200);
   assert.deepEqual(await response.json(),original);
   await page.getByText('تم اعتماد سياسة الأجر وتسجيلها.',{exact:true}).waitFor();
   await coverage.checkpoint(page);await page.reload();await openOperatorSection(page,'أجور الكباتن');
   await page.getByText('سجل السياسات',{exact:true}).waitFor();
   const denied=await browser.newPage({viewport:{width:1280,height:800}});
   await serveFixtureRole(denied,operatorOrigin,'operator',{gateway:true});
   await coverage.start(denied,'operator',operatorOrigin);
   await denied.goto(operatorOrigin);await login(denied,ungranted);
   await openOperatorSection(denied,'أجور الكباتن');
   await denied.getByText('ليس لهذا الحساب إذن إدارة سياسة الأجر أو قراءة قيود الأرباح.',{exact:true}).waitFor();
   await denied.getByLabel('البحث في الأقسام والمتاجر والحملات وحالات الدعم',{exact:true}).waitFor();
   console.log('PASS Operator policy approval, lost response, replay and reload');
  }else if(mode==='lookups'){
   const page=await browser.newPage({viewport:{width:1280,height:800}});
   await serveFixtureRole(page,operatorOrigin,'operator',{gateway:true});
   await coverage.start(page,'operator',operatorOrigin);
   await page.goto(operatorOrigin);await login(page,operator);
   await openOperatorSection(page,'أجور الكباتن');
   const search=async(label,path,id,status)=>{
    const input=page.getByLabel(label,{exact:true});
    await input.fill(String(id));
    assert.equal(await input.inputValue(),String(id));
    const submit=page.locator('form').filter({has:input}).getByRole('button',{name:'بحث',exact:true});
    const [result]=await Promise.all([page.waitForResponse(r=>new URL(r.url()).pathname===path+'/'+id&&r.request().method()==='GET'),submit.click()]);
    assert.equal(result.status(),status);
    if(status===200)await page.getByText(new RegExp('^الطلب '+id+' · الكابتن ')).waitFor();
   };
   await search('البحث عن قيد برقم الطلب','/operator/captain-earnings',orderId,200);
   await search('البحث عن قيد برقم الطلب','/operator/captain-earnings',9007199254740991,404);
   await page.getByText('لم يُعثر على سجل لهذا الطلب.',{exact:true}).waitFor();
   if(version){
    await search('البحث عن تسوية برقم الطلب','/operator/captain-legacy-pay',version,200);
    await search('البحث عن تسوية برقم الطلب','/operator/captain-legacy-pay',9007199254740991,404);
   }
   console.log('PASS Operator exact earnings and legacy lookup, including unknown orders');
  }else if(mode==='foreign'){
   const page=await browser.newPage({viewport:{width:390,height:844}});
   await serveFixtureRole(page,captainOrigin,'captain',{gateway:true});
   await coverage.start(page,'captain',captainOrigin);
   await page.goto(captainOrigin);await login(page,operator);
   await page.getByRole('button',{name:'المزيد',exact:true}).click();
   await page.getByRole('button',{name:'الأرباح',exact:true}).click();
   await page.getByLabel('رقم الطلب',{exact:true}).fill(String(orderId));
   const result=page.waitForResponse(r=>new URL(r.url()).pathname===`/captain/earnings/${orderId}`);
   await page.getByRole('button',{name:'البحث عن القيد',exact:true}).click();
   assert.equal((await result).status(),404);
   await page.getByText('لا يوجد قيد أرباح مؤكد لهذا الطلب في حسابك.',{exact:true}).waitFor();
   console.log('PASS Captain foreign-order lookup remains private');
  }else if(mode==='self'){
   const page=await browser.newPage({viewport:{width:1280,height:800}});
   await serveFixtureRole(page,operatorOrigin,'operator',{gateway:true});
   await coverage.start(page,'operator',operatorOrigin);
   await page.goto(operatorOrigin);await login(page,captain);
   await openOperatorSection(page,'أجور الكباتن');
   await page.getByLabel('البحث عن تسوية برقم الطلب',{exact:true}).fill(String(orderId));
   const result=page.waitForResponse(r=>new URL(r.url()).pathname===`/operator/captain-legacy-pay/${orderId}`);
   await page.locator('form').filter({has:page.getByLabel('البحث عن تسوية برقم الطلب',{exact:true})})
    .getByRole('button',{name:'بحث',exact:true}).click();
   assert.equal((await result).status(),404);
   await page.getByText('لم يُعثر على سجل لهذا الطلب.',{exact:true}).waitFor();
   assert.equal(await page.getByRole('button',{name:'مراجعة الأجر',exact:true}).count(),0);
   console.log('PASS Operator cannot review own Captain compensation');
  }else if(mode==='legacy'){
   const page=await browser.newPage({viewport:{width:1280,height:800}});
   await serveFixtureRole(page,operatorOrigin,'operator',{gateway:true});
   await coverage.start(page,'operator',operatorOrigin);
   await page.goto(operatorOrigin);await login(page,operator);
   await openOperatorSection(page,'أجور الكباتن');
   await page.getByLabel('البحث عن تسوية برقم الطلب',{exact:true}).fill(String(orderId));
   const lookup=page.waitForResponse(r=>new URL(r.url()).pathname===`/operator/captain-legacy-pay/${orderId}`);
   await page.locator('form').filter({has:page.getByLabel('البحث عن تسوية برقم الطلب',{exact:true})})
    .getByRole('button',{name:'بحث',exact:true}).click();
   assert.equal((await lookup).status(),200);
   await page.getByText(new RegExp('الطلب '+orderId+' · الكابتن 4')).waitFor();
   await page.getByRole('button',{name:'مراجعة الأجر',exact:true}).first().click();
   const dialog=page.getByRole('dialog',{name:'مراجعة تسوية أجر سابق'});
   await dialog.getByLabel('سياسة الأجر المعتمدة',{exact:true}).click();
   await page.getByText(new RegExp('الإصدار '+version+' ·')).click();
   await dialog.getByLabel('سبب التسوية',{exact:true}).fill('تمت مراجعة المهمة السابقة');
   let original,finish;
   const intercepted=new Promise(resolve=>{finish=resolve;});
   await page.route(url=>url.pathname==='/operator/captain-legacy-pay',async route=>{
    if(route.request().method()!=='POST'){await route.continue();return;}
    const response=await route.fetch();assert.equal(response.status(),200);
    original=await response.json();await route.abort('failed');finish();
   });
   await dialog.getByRole('button',{name:'تأكيد التسوية',exact:true}).click();
   await Promise.race([intercepted,new Promise((_,reject)=>setTimeout(()=>reject(new Error('Legacy POST not intercepted')),15000).unref())]);
   await page.getByText('طلب تسوية لم تُحسم نتيجته',{exact:true}).waitFor();
   assert.ok(original?.requestId);
   await page.unrouteAll();
   await page.getByRole('button',{name:'استعادة التسوية',exact:true}).click();
   const replay=page.waitForResponse(r=>new URL(r.url()).pathname==='/operator/captain-legacy-pay'&&r.request().method()==='POST');
   await page.getByRole('button',{name:'تأكيد الاستعادة',exact:true}).click();
   const response=await replay;assert.equal(response.status(),200);
   assert.deepEqual(await response.json(),original);
   await page.getByText('تم تسجيل تسوية الأجر للطلب.',{exact:true}).waitFor();
   console.log('PASS Operator legacy resolution, lost response and replay');
  }else if(mode==='missing'){
   const page=await browser.newPage({viewport:{width:390,height:844}});
   await serveFixtureRole(page,captainOrigin,'captain',{gateway:true});
   await coverage.start(page,'captain',captainOrigin);
   await page.goto(captainOrigin);await login(page,captain);
   const response=page.waitForResponse(r=>new URL(r.url()).pathname===`/orders/${orderId}/delivery`&&r.request().method()==='POST');
   await page.getByRole('button',{name:'قبول المهمة',exact:true}).click();
   const denied=await response;
   assert.equal(denied.status(),422);
   assert.equal((await denied.json()).code,'captain_pay_unavailable');
   await page.getByText('لم تعتمد المالية أجر هذه المهمة بعد. حدّث القائمة لاحقًا أو تواصل مع الدعم.',{exact:true}).waitFor();
   console.log('PASS Captain missing policy guidance');
  }else{
   const page=await browser.newPage({viewport:{width:390,height:844}});
   await serveFixtureRole(page,captainOrigin,'captain',{gateway:true});
   await coverage.start(page,'captain',captainOrigin);
   await page.goto(captainOrigin);await login(page,captain);
   await page.getByRole('button',{name:'المزيد',exact:true}).click();
   await page.getByRole('button',{name:'الأرباح',exact:true}).click();
   await page.getByText(mode==='pending'?'أرباح بانتظار التأكيد':'أحدث قيود الأرباح المؤكدة',{exact:true}).waitFor();
   await page.getByText('الطلب '+orderId+' · إصدار السياسة',{exact:false}).waitFor();
   if(mode==='confirmed'){
    await page.getByLabel('رقم الطلب',{exact:true}).fill(String(orderId));
    const found=page.waitForResponse(r=>new URL(r.url()).pathname===`/captain/earnings/${orderId}`);
    await page.getByRole('button',{name:'البحث عن القيد',exact:true}).click();
    assert.equal((await found).status(),200);
   }
   await coverage.checkpoint(page);await page.reload();
   await page.getByText(mode==='pending'?'أرباح بانتظار التأكيد':'أحدث قيود الأرباح المؤكدة',{exact:true}).waitFor();
   console.log('PASS Captain earnings '+mode+' and reload');
  }
 }finally{try{await coverage.finishAll();}finally{await browser.close();};}
})().catch(error=>{console.error(error.message);process.exitCode=1;});
