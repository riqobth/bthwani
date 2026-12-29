// Run against the local --private-image-demo scenario with an empty image.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide synthetic state, axe path and local port');
const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAACAAAAAgCAIAAAD8GO2jAAAAKklEQVR4nGNQqNhHU8QwasGoBaMWjFowasGoBaMWjFowasGoBaMWDBULAPn8WEwCW+kDAAAAAElFTkSuQmCC','base64');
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
  const page=await context.newPage();await page.goto(origin);
  await page.getByRole('button',{name:'المنتجات والمخزون',exact:true}).click({timeout:60000});
  await page.getByRole('button',{name:'إضافة من الكتالوج'}).click();
  await page.getByRole('textbox',{name:'اسم المنتج أو الباركود'}).fill('منتج صورة تجريبي');
  await page.getByRole('button',{name:'بحث في الكتالوج'}).click();
  await page.getByRole('button',{name:/خاص بمتجرك.*منتج صورة تجريبي/}).click({timeout:30000});
  await page.getByText('لم تُضف صورة لهذا المنتج.').waitFor();
  const chooser=page.waitForEvent('filechooser');
  await page.getByRole('button',{name:'اختيار صورة المنتج'}).click();
  await (await chooser).setFiles({name:'synthetic.png',mimeType:'image/png',buffer:png});
  const save=page.getByRole('button',{name:'حفظ صورة المنتج'});
  await save.waitFor();assert.equal(await save.isDisabled(),true);
  await page.getByRole('button',{name:'أؤكد حق استخدام الصورة للمتجر'}).click();
  await page.getByRole('textbox',{name:'مرجع حق الاستخدام'}).fill('صورة تجريبية أنشئت محليًا');
  assert.equal(await save.isEnabled(),true);
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=>(await window.axe.run(document.querySelector('[data-testid="private-product-image-editor"]'),{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  const writes=[];
  await context.route('**/catalogue/variants/*/image',async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   writes.push(route.request().postDataJSON());
   if(writes.length===1){const response=await route.fetch();assert.equal(response.status(),200);return route.abort('failed')}
   return route.continue();
  });
  await save.click();
  await page.getByRole('button',{name:'إعادة تأكيد العملية'}).click({timeout:30000});
  await page.getByText('حُفظت صورة المنتج.').waitFor();
  assert.equal(writes.length,2);assert.deepEqual(writes[0],writes[1]);
  await page.getByRole('button',{name:'إعادة تحميل الصورة'}).click();
  await page.getByRole('button',{name:'إزالة الصورة'}).waitFor();
  await page.getByRole('button',{name:'إزالة الصورة'}).click();
  await page.getByText('أزيلت صورة المنتج.').waitFor();
  await page.getByRole('button',{name:'إعادة تحميل الصورة'}).click();
  await page.getByText('لم تُضف صورة لهذا المنتج.').waitFor();
  console.log('PASS private product upload, rights, lost response replay, removal, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
