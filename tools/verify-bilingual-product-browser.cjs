// Run against the local --bilingual-demo scenario.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+role+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const result=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(result.ok()||result.status()===303);
 const page=await context.newPage();await page.goto(origin);return {context,page};
}
async function accessible(page,selector){
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await page.addScriptTag({path:axe});
 const violations=await page.evaluate(async selector=>(await window.axe.run(document.querySelector(selector),
  {runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>({id:v.id,targets:v.nodes.map(n=>n.target)})),selector);
 assert.deepEqual(violations,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const customer=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const browse=await customer.newPage();
  await browse.goto('http://customer.localhost:'+port+'/?browse=1&search=1');
  await browse.getByRole('tab',{name:'المنتجات'}).click({timeout:60000});
  await browse.getByLabel('البحث عن منتج في جميع المتاجر').fill('Synthetic honey');
  await browse.getByRole('button',{name:'بحث في كل المتاجر'}).click();
  await browse.getByRole('button',{name:/عرض تفاصيل مقارنة عسل تجريبي/}).click({timeout:30000});
  await browse.getByText('Synthetic local honey').waitFor({timeout:30000});
  await browse.getByText('عسل محلي تجريبي').waitFor();
  const merchant=await login(browser,'merchant'),mp=merchant.page;
  await mp.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click({timeout:60000});
  await mp.getByRole('button',{name:'إضافة من الكتالوج'}).click();
  await mp.getByRole('textbox',{name:'اسم المنتج أو الباركود'}).fill('قهوة ترجمة تجريبية');
  await mp.getByRole('button',{name:'بحث في الكتالوج'}).click();
  await mp.getByRole('button',{name:/خاص بمتجرك.*قهوة ترجمة تجريبية/}).click({timeout:30000});
  await mp.getByRole('button',{name:'الأسماء والأوصاف'}).click();
  const name=mp.getByRole('textbox',{name:'اسم المنتج بالإنجليزية (اختياري)'});
  assert.equal(await name.inputValue(),'Synthetic coffee');
  await name.fill('Synthetic coffee updated');
  await accessible(mp,'[data-testid=private-product-content-editor]');
  let writes=0;
  await merchant.context.route('**/catalogue/products/*/content',async route=>{
   writes++;
   if(writes===1){const response=await route.fetch();assert.equal(response.status(),200);return route.abort('failed')}
   return route.continue();
  });
  await mp.getByRole('button',{name:'حفظ بيانات المنتج'}).click();
  await mp.getByText(/تعذر تأكيد الحفظ/).waitFor();
  await mp.getByRole('button',{name:'حفظ بيانات المنتج'}).click();
  await mp.getByText('حُفظت بيانات المنتج.').waitFor();
  assert.equal(writes,2);
  await mp.getByRole('button',{name:'الأسماء والأوصاف'}).click();
  assert.equal(await name.inputValue(),'Synthetic coffee updated');
  await mp.getByRole('button',{name:'إغلاق بيانات المنتج'}).click();
  await mp.getByRole('button',{name:'اقتراح منتج ومتابعة الاقتراحات'}).click();
  await mp.getByRole('button',{name:'أؤكد حصولي على موافقة أصحاب الحقوق للنشر'}).click();
  await mp.getByRole('button',{name:'طلب إتاحة المنتج للمتاجر'}).click();
  await mp.getByText('أُرسل طلب نشر المنتج للمراجعة.').waitFor();
  const title='مقترح ترجمة اختبار '+Date.now();
  await mp.getByRole('textbox',{name:'ابحث عن تصنيف'}).fill('تصنيف مخبز التجربة');
  await mp.getByRole('button',{name:/تصنيف مخبز التجربة/}).first().click();
  await mp.getByRole('textbox',{name:'اسم المنتج المقترح'}).fill(title);
  await mp.getByRole('button',{name:'إضافة أسماء وأوصاف اختيارية'}).click();
  await mp.getByRole('textbox',{name:'اسم المنتج بالإنجليزية (اختياري)'}).fill('Proposed coffee');
  await mp.getByRole('textbox',{name:'وصف المنتج بالعربية (اختياري)'}).fill('وصف تجريبي');
  await mp.getByRole('textbox',{name:'المتغير أو الحجم المقترح'}).fill('كيس');
  const proposals=[];
  await merchant.context.route('**/stores/*/catalogue-proposals',async route=>{
   if(route.request().method()!=='POST')return route.continue();
   proposals.push(route.request().postDataJSON());
   if(proposals.length===1){const response=await route.fetch();assert.equal(response.status(),200);return route.abort('failed')}
   return route.continue();
  });
  await mp.getByRole('button',{name:'إرسال الاقتراح'}).click();
  await mp.getByRole('button',{name:'إعادة تأكيد الاقتراح'}).waitFor();
  await mp.reload();
  await mp.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click({timeout:60000});
  await mp.getByRole('button',{name:'إضافة من الكتالوج'}).click();
  await mp.getByRole('button',{name:'اقتراح منتج ومتابعة الاقتراحات'}).click();
  await mp.getByRole('button',{name:'إعادة تأكيد الاقتراح'}).click();
  await mp.getByText('أُرسل الاقتراح للمراجعة.').waitFor();
  assert.equal(proposals.length,2);assert.deepEqual(proposals[0],proposals[1]);
  const operator=await login(browser,'operator'),op=operator.page;
  await op.getByRole('button',{name:'الكتالوج والمنتجات',exact:true}).click({timeout:60000});
  await op.getByText('اقتراحات المنتجات',{exact:true}).click();
  const proposal=op.getByRole('row').filter({hasText:'قهوة ترجمة تجريبية'});
  await proposal.getByRole('button',{name:'مراجعة'}).click({timeout:30000});
  const review=op.getByRole('dialog');
  await review.getByText(/Synthetic coffee updated/).waitFor();
  await review.getByPlaceholder('ملاحظة للتاجر، مطلوبة عند الرفض').fill('إنهاء التحقق التجريبي');
  await review.getByRole('button',{name:'رفض'}).click();
  await review.waitFor({state:'hidden'});
  const submitted=op.getByRole('row').filter({hasText:title});
  await submitted.getByRole('button',{name:'مراجعة'}).click();
  await review.getByText(/Proposed coffee/).waitFor();
  await review.getByPlaceholder('ملاحظة للتاجر، مطلوبة عند الرفض').fill('إنهاء التحقق التجريبي');
  await review.getByRole('button',{name:'رفض'}).click();
  await review.waitFor({state:'hidden'});
  await op.getByText('المنتجات',{exact:true}).first().click();
  const search=op.getByLabel('البحث في المنتجات المتاحة للمتاجر');
  await search.fill('مقارنة عسل تجريبي');await search.press('Enter');
  const row=op.getByRole('row').filter({hasText:'مقارنة عسل تجريبي'});
  await row.getByRole('button',{name:'الأسماء والأوصاف'}).click({timeout:30000});
  const dialog=op.getByRole('dialog');
  assert.equal(await dialog.getByRole('textbox',{name:'اسم المنتج بالإنجليزية'}).inputValue(),'Synthetic honey');
  await dialog.getByRole('textbox',{name:'وصف المنتج بالإنجليزية'}).fill('Synthetic local honey updated');
  await accessible(op,'[role=dialog]');
  await dialog.getByRole('button',{name:'حفظ الأسماء والأوصاف'}).click();
  await dialog.waitFor({state:'hidden'});
  await row.getByRole('button',{name:'الأسماء والأوصاف'}).click();
  assert.equal(await dialog.getByRole('textbox',{name:'وصف المنتج بالإنجليزية'}).inputValue(),'Synthetic local honey updated');
  console.log('PASS bilingual public search and details, private and shared editing, durable readback, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
