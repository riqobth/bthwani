// Run after resetting the synthetic development profile and starting --import-demo.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {randomUUID}=require('node:crypto');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe)throw Error('Provide synthetic state and axe path');
async function choose(page,file){
 const wait=page.waitForEvent('filechooser');
 await page.getByRole('button',{name:'اختيار ملف CSV أو Excel'}).click();
 await (await wait).setFiles(file);
}
async function accessible(page){
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await page.addScriptTag({path:axe});
 const errors=await page.evaluate(async()=> (await window.axe.run({runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(x=>x.id));
 assert.deepEqual(errors,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const origin='http://merchant.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();
  await page.goto(origin);
  await page.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click({timeout:60000});
  await page.getByRole('button',{name:'اختيار ملف CSV أو Excel'}).waitFor({timeout:30000});
  let creates=0,advances=0;
  await choose(page,path.join(process.cwd(),'tools/fixtures/catalogue-import.xlsx'));
  await page.getByRole('button',{name:'مراجعة الصفوف'}).click({timeout:30000});
  await page.getByText('صف 2 · استيراد تجريبي أول').waitFor();
  await choose(page,{name:'offers.csv',mimeType:'text/csv',buffer:Buffer.from(
   'title,unit,priceMinor,currency,stockQty,available\nاستيراد تجريبي أول,قطعة,100,YER,5,true\nاستيراد تجريبي ثان,قطعة,0,YER,5,true')});
  await page.getByRole('button',{name:'مراجعة الصفوف'}).click();
  await page.getByRole('button',{name:'تصحيح بيانات الصف'}).nth(1).click();
  await page.getByRole('textbox',{name:'السعر بالوحدة الصغرى'}).first().fill('200');
  await page.getByRole('button',{name:'إنهاء تعديل الصف'}).click();
  await page.getByRole('button',{name:'اقتراح مطابقات بالأسماء'}).click();
  await page.getByRole('button',{name:/استيراد تجريبي أول.*قطعة/}).first().click({timeout:30000});
  await page.getByRole('button',{name:/استيراد تجريبي ثان.*قطعة/}).first().click();
  await accessible(page);
  await context.route('**/stores/*/catalogue-import',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   creates++;
   if(creates!==1)return route.continue();
   const request=route.request(),body=request.postDataJSON(),response=await route.fetch();
   assert.equal(response.status(),200);
   const headers=await request.allHeaders();
   const url=request.url().replace(/\/catalogue-import$/,'/catalogue/offers');
   const collision=await context.request.post(url,{headers:{'x-merchant-context':headers['x-merchant-context'],Origin:origin,Referer:origin+'/', 'content-type':'application/json'},data:{
    ...body.commands[1].input,requestId:randomUUID()}});
   assert.equal(collision.status(),200);
   return route.abort('failed');
  });
  await context.route('**/stores/*/catalogue-import/advance',async route=>{
   advances++;
   if(advances===1){const response=await route.fetch();assert.equal(response.status(),200);return route.abort('failed')}
   return route.continue();
  });
  await page.getByRole('button',{name:/اعتماد إنشاء 2 عرضًا جديدًا/}).click();
  await page.getByRole('button',{name:'إعادة حفظ الدفعة بالمرجع نفسه'}).waitFor();
  await page.reload();
  await page.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click({timeout:60000});
  await page.getByRole('button',{name:'تنفيذ أو استئناف الدفعة'}).click({timeout:30000});
  await page.getByText(/لم تتأكد نتيجة الصف الحالي/).waitFor();
  await page.reload();
  await page.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click({timeout:60000});
  await page.getByRole('button',{name:'تنفيذ أو استئناف الدفعة'}).click();
  await page.getByText(/رُفض الصف الحالي/).first().waitFor({timeout:30000});
  await page.getByText(/تم تأكيد 1 من 2/).waitFor();
  const receipt=page.getByText(/استيراد تجريبي أول.*عرض #/);
  const originalReceipt=await receipt.textContent();
  assert.ok(originalReceipt);
  await page.getByRole('button',{name:'إنهاء بعد الرفض'}).click();
  await page.getByRole('button',{name:'تأكيد ترك الصفوف المتبقية'}).click();
  assert.equal(await receipt.textContent(),originalReceipt);
  await page.getByRole('button',{name:'مراجعة الصفوف المتبقية وتصحيحها'}).click();
  await page.getByText('صف 2 · استيراد تجريبي ثان').waitFor();
  await page.getByRole('button',{name:'تصحيح بيانات الصف'}).click();
  await page.getByRole('textbox',{name:'السعر بالوحدة الصغرى'}).fill('250');
  await page.getByRole('button',{name:'إنهاء تعديل الصف'}).click();
  await page.getByRole('button',{name:'تحديد التحديث للاعتماد'}).click();
  await page.getByRole('button',{name:/اعتماد 1 عرضًا بالأسعار والكميات المعروضة/}).click();
  await page.getByRole('button',{name:'تنفيذ أو استئناف الدفعة'}).click();
  await page.getByRole('button',{name:'إغلاق الدفعة'}).click({timeout:30000});
  await page.getByText('تم إغلاق الدفعة.').waitFor();
  assert.equal(creates,2);
  console.log('PASS XLSX/CSV preview, correction, RTL/axe, lost responses, partial rejection and reviewed recovery');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
