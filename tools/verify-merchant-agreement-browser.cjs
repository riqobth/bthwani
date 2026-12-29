// Run with --merchant-agreement-demo in a disposable local profile.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH;
if(!state||!axe)throw Error('Provide synthetic state and axe path');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const origin='http://merchant.localhost:'+(process.env.BTHWANI_PORT||'60279');
  const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();
  let reads=0,deny=false,writes=0;
  await context.route('**/stores/*/agreement-versions',async route=>{
   reads++;
   if(deny)return route.fulfill({status:404,contentType:'application/json',body:'{}'});
   return route.continue();
  });
  await context.route('**/stores/*/agreement-versions/*/consent',async route=>{
   writes++;
   const response=await route.fetch();
   assert.equal(response.status(),200);
   return route.abort('failed');
  });
  await page.goto(origin+'/?section=finance');
  const consent=page.getByRole('button',{name:'الموافقة على هذه النسخة'});
  const already=process.env.BTHWANI_AGREEMENT_ALREADY_CONSENTED==='1';
  await (already?page.getByText('الموافقة مسجلة'):consent).waitFor({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  assert.deepEqual(await page.evaluate(async()=>(await window.axe.run(document,{
   runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
  deny=true;
  await page.getByTestId('merchant-agreements').getByRole('button',{name:'تحديث الاتفاقيات'}).click();
  await page.getByText('لم تعد مخولًا لعرض اتفاقيات هذا المتجر. تحقق من صلاحية الملكية.').waitFor();
  assert.equal(await consent.count(),0);
  deny=false;
  await page.getByTestId('merchant-agreements').getByRole('button',{name:'إعادة المحاولة'}).click();
  await (already?page.getByText('الموافقة مسجلة'):consent).waitFor();
  if(!already){
   await page.evaluate(()=>{
   window.effort={clicks:0,entries:0};
   document.addEventListener('click',()=>window.effort.clicks++,true);
   document.addEventListener('input',()=>window.effort.entries++,true);
   });
   await consent.click();
   await page.getByRole('button',{name:'تأكيد الموافقة التجريبية'}).click();
   await page.getByText('الموافقة مسجلة').waitFor({timeout:60000});
   assert.deepEqual(await page.evaluate(()=>window.effort),{clicks:2,entries:0});
   assert.equal(writes,1);
  }
  assert.ok(reads>=(already?3:4));
  await page.reload();
  await page.getByText('الموافقة مسجلة').waitFor({timeout:60000});
  assert.equal(await consent.count(),0);
  await page.getByRole('button',{name:'نظرة عامة',exact:true}).click();
  deny=true;
  await page.getByRole('button',{name:'الاتفاقيات والمالية',exact:true}).click();
  await page.getByText('لم تعد مخولًا لعرض اتفاقيات هذا المتجر. تحقق من صلاحية الملكية.').waitFor();
  assert.equal(await page.getByText('الموافقة مسجلة').count(),0);
  console.log(already?'PASS owner readback, denial, retry, reentry, RTL and axe':
   'PASS owner load, denial, retry, lost consent response, durable readback, reentry, RTL and axe; 2 clicks 0 entries');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
