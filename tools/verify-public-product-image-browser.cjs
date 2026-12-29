// Run against the local --private-image-demo scenario with the public image empty.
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
  const origin='http://operator.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'operator.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();await page.goto(origin);
  await page.getByRole('button',{name:'الكتالوج والمنتجات',exact:true}).click({timeout:60000});
  await page.getByLabel('البحث في المنتجات المتاحة للمتاجر').fill('منتج صورة عام تجريبي');
  await page.getByLabel('البحث في المنتجات المتاحة للمتاجر').press('Enter');
  const row=page.getByRole('row').filter({hasText:'منتج صورة عام تجريبي'});
  await row.getByRole('button',{name:'صورة المتغير'}).click({timeout:30000});
  const dialog=page.getByRole('dialog');
  await dialog.getByRole('button',{name:'اختيار صورة'}).waitFor();
  await dialog.locator('input[type=file]').setInputFiles({name:'synthetic.png',mimeType:'image/png',buffer:png});
  await dialog.getByRole('button',{name:'حفظ الصورة'}).click();
  await dialog.getByText('تم حفظ الصورة.').waitFor();
  await dialog.getByRole('button',{name:'إغلاق'}).last().click();
  await row.getByRole('button',{name:'صورة المتغير'}).click();
  await dialog.getByRole('button',{name:'إزالة الصورة'}).waitFor();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=>(await window.axe.run(document.querySelector('[role=dialog]'),
   {runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  await dialog.getByRole('button',{name:'إزالة الصورة'}).click();
  await dialog.getByText('تم حفظ الصورة.').waitFor();
  console.log('PASS public product image upload, durable readback, removal, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
