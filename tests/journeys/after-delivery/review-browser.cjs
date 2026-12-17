const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');

async function verify(){
 const [url,customer,merchant,order,storeName]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const coverage=new BrowserCoverage();
 const browser=await launchBrowser();
 try{
  const open=async(role,[email,password],target)=>{
   const page=await browser.newPage({viewport:{width:390,height:844}});
   const root=path.resolve(process.env.BTHWANI_WORKTREE,'apps',role,'dist');
   await page.route(url+'/**',route=>{
    const pathname=new URL(route.request().url()).pathname;
    if(pathname==='/')return route.fulfill({path:path.join(root,'index.html')});
    if(pathname.startsWith('/_expo/')||pathname.startsWith('/assets/')){
     const file=path.resolve(root,'.'+pathname);
     assert.ok(file.startsWith(root+path.sep));
     return route.fulfill({path:file});
    }
    return route.continue();
   });
   await coverage.start(page,role,url);
   await page.goto(url+target);
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   return page;
  };
  const buyer=await open('customer',customer,'/?order='+order.id);
  const store=await open('merchant',merchant,'/');
  await store.getByText(storeName,{exact:true}).first().click();
  const receipt=buyer.getByTestId('customer-order-receipt');
  const reportButton=receipt.getByRole('button',{name:'الإبلاغ عن مشكلة في الطلب',exact:true});
  const reportPath='/orders/'+order.id+'/after-delivery-review';
  const ackPath='/stores/'+order.storeId+'/orders/'+order.id+'/after-delivery-review';
  let reports=0,acks=0;
  buyer.on('request',r=>{if(new URL(r.url()).pathname===reportPath&&r.method()==='PUT')reports++});
  store.on('request',r=>{if(new URL(r.url()).pathname===ackPath&&r.method()==='PUT')acks++});
  await reportButton.click();
  await receipt.getByRole('button',{name:'صنف تالف',exact:true}).click();
  await receipt.getByRole('button',{name:'رجوع دون إرسال',exact:true}).click();
  assert.equal(reports,0);
  await reportButton.click();
  await receipt.getByRole('button',{name:'صنف تالف',exact:true}).click();
  await buyer.route(u=>u.pathname===reportPath,async route=>{
   assert.equal(route.request().method(),'PUT');
   assert.equal((await route.fetch()).status(),200);
   await route.abort();
  },{times:1});
  await receipt.getByRole('button',{name:'إرسال البلاغ',exact:true}).click();
  await receipt.getByText('البلاغ مسجّل وبانتظار استلام المتجر.',{exact:true}).waitFor();
  await buyer.reload();
  await receipt.getByText('البلاغ مسجّل وبانتظار استلام المتجر.',{exact:true}).waitFor();
  const followUp=store.getByRole('button',{name:'تحتاج متابعة',exact:true});
  const past=store.getByRole('button',{name:'طلبات المتجر السابقة',exact:true});
  const none=store.getByText('لا توجد طلبات تحتاج متابعة الآن.',{exact:true});
  const orderRead='/stores/'+order.storeId+'/orders/'+order.id;
  const storeOrder=store.getByText(new RegExp('طلب #'+order.id+' —')).locator('..');
  await followUp.click();
  await store.getByText('بلاغ ما بعد التسليم: صنف تالف',{exact:true}).waitFor();
  await store.route(u=>u.pathname===ackPath,async route=>{
   assert.equal(route.request().method(),'PUT');
   assert.equal((await route.fetch()).status(),200);
   await route.abort();
  },{times:1});
  const acknowledged=store.waitForResponse(r=>new URL(r.url()).pathname===orderRead&&r.request().method()==='GET'&&r.status()===200);
  await store.getByRole('button',{name:'تأكيد استلام البلاغ',exact:true}).click();
  assert.ok((await (await acknowledged).json()).afterDeliveryReview.acknowledgedAt);
  await store.getByText('تم التحقق من استلام البلاغ.',{exact:true}).waitFor();
  await none.waitFor();
  await past.click();
  await storeOrder.getByText('تم تأكيد استلام البلاغ.',{exact:true}).waitFor();
  await buyer.reload();
  await receipt.getByText('أكّد المتجر استلام البلاغ.',{exact:true}).waitFor();
  assert.equal(reports,1);assert.equal(acks,1);
  const item=order.items[0];
  const returnPath='/stores/'+order.storeId+'/orders/'+order.id+'/returns/'+item.itemId;
  const chooseLine=store.getByRole('button',{name:item.title+' · '+item.quantity+' '+item.unit,exact:true});
  assert.equal(await store.getByRole('button',{name:'حفظ نتيجة الفحص',exact:true}).count(),0);
  const writes=[];
  store.on('request',r=>{if(new URL(r.url()).pathname===returnPath&&r.method()==='PUT')writes.push(r.postDataJSON())});
  const loseReturnReply=()=>store.route(u=>u.pathname===returnPath,async route=>{
   assert.equal(route.request().method(),'PUT');
   assert.equal((await route.fetch()).status(),200);
   await route.abort();
  },{times:1});
  await chooseLine.click();
  await store.getByLabel('الكمية المستلمة فعليًا').fill('١');
  await loseReturnReply();
  await store.getByRole('button',{name:'تأكيد الاستلام الفعلي',exact:true}).click();
  await store.getByText(item.title+': استُلم 1 '+item.unit+' · بانتظار الفحص',{exact:true}).waitFor();
  await buyer.reload();
  await receipt.getByText(item.title+': استلم المتجر 1 · بانتظار الفحص',{exact:true}).waitFor();
  await followUp.click();
  await store.getByText(item.title+': استُلم 1 '+item.unit+' · بانتظار الفحص',{exact:true}).waitFor();
  await chooseLine.click();
  await store.getByRole('button',{name:'تالف',exact:true}).click();
  await loseReturnReply();
  const inspected=store.waitForResponse(r=>new URL(r.url()).pathname===orderRead&&r.request().method()==='GET'&&r.status()===200);
  await store.getByRole('button',{name:'حفظ نتيجة الفحص',exact:true}).click();
  assert.equal((await (await inspected).json()).returnedItems[0].condition,'damaged');
  await store.getByText('تم التحقق من السجل بعد إعادة القراءة.',{exact:true}).waitFor();
  await none.waitFor();
  await past.click();
  await store.getByText(item.title+': استُلم 1 '+item.unit+' · تالف',{exact:true}).waitFor();
  assert.ok(await store.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
  await buyer.reload();
  await receipt.getByText(item.title+': استلم المتجر 1 · نتيجة الفحص: تالف',{exact:true}).waitFor();
  assert.deepEqual(writes,[{action:'receive',quantity:1},{action:'inspect',condition:'damaged'}]);
  console.log('PASS Merchant and Customer recover the recorded physical receipt and inspection without repeating writes, including when follow-up disappears');
  await coverage.finishAll();
  console.log('PASS Customer report and Merchant acknowledgement survive lost responses and reload without replay');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error('After-delivery browser check:',e.message.split('\n').slice(0,4).join('\n'),e.stack.split('\n').filter(l=>l.includes('review-browser.cjs:')).join('\n'));process.exitCode=1});
