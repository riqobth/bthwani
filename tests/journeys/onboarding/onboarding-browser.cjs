const {verifyBrandFont}=require('../_shared/verify-brand-font.cjs');
const { BrowserCoverage } = require('../_shared/browser-coverage.cjs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { readFileSync }=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [url,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const coverage = new BrowserCoverage();
 const browser=await launchBrowser();
 const {themes}=await import('../../../packages/design-tokens/src/index.ts');
 const rgb=hex=>'rgb('+hex.slice(1).match(/../g).map(x=>Number.parseInt(x,16)).join(', ')+')';
 async function verifyAction(page,mode){
  await verifyBrandFont(page,"merchant");
  const expected=rgb(themes[mode].action),expectedText=rgb(themes[mode].onAction);
  for(const label of ['البريد الإلكتروني','كلمة المرور']){
   assert.equal(await page.getByLabel(label,{exact:true}).count(),1);
   assert.equal(await page.getByText(label,{exact:true}).count(),1);
   assert.equal(await page.getByPlaceholder(label,{exact:true}).count(),0);
  }
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  const button=page.getByRole('button',{name:'دخول',exact:true});
  await button.waitFor();
  await expectTone(page,button,'دخول',expected,expectedText);
 }
 async function expectTone(page,button,label,expected,expectedText){
  const element=await button.elementHandle();
  await page.waitForFunction(({element,label,expected,expectedText})=>{
   const labels=[...element.querySelectorAll('*')].filter(node=>node.textContent.trim()===label);
   return getComputedStyle(element).backgroundColor===expected&&labels.some(node=>getComputedStyle(node).color===expectedText);
  },{element,label,expected,expectedText},{timeout:10000});
 }
 try{
  const dark=await browser.newContext({colorScheme:'dark',reducedMotion:'reduce'});
  const darkPage=await dark.newPage();
  await coverage.start(darkPage, 'merchant', url);
  await darkPage.goto(url);
  // Merchant Web starts light even with a dark browser preference.
  await verifyAction(darkPage,'light');
  await coverage.finish(darkPage);
  await dark.close();
  const context=await browser.newContext({colorScheme:'light',reducedMotion:'reduce'});
  const page=await context.newPage();
  await coverage.start(page, 'merchant', url);
  await page.goto(url);
  await verifyAction(page,'light');
  console.log('PASS Merchant Web sign-in uses canonical light colors in both browser contexts');
  await page.getByText('إنشاء حساب جديد',{exact:true}).click();
  await page.getByText('إكمال إنشاء الحساب',{exact:true}).waitFor();
  assert.equal((await context.request.get(url+'/me')).status(),404);
  await page.getByText('إكمال إنشاء الحساب',{exact:true}).click();
  await page.getByText('إرسال طلب الانضمام كتاجر',{exact:true}).waitFor();
  const response=await context.request.get(url+'/me');
  assert.equal(response.status(),200);
  const person=await response.json();
  assert.equal(person.merchantState,'none');
  assert.equal(person.captainState,'none');
  assert.equal(person.isOperator,false);
  const account=page.getByRole('button',{name:'الحساب',exact:true});
  await account.click();
  await page.getByRole('button',{name:'المظهر الداكن',exact:true}).click();
  const enrollLabel='إرسال طلب الانضمام كتاجر';
  const enroll=page.getByRole('button',{name:enrollLabel,exact:true});
  await expectTone(page,enroll,enrollLabel,rgb(themes.dark.surface),rgb(themes.dark.text));
  await enroll.click();
  const pending=page.getByText('طلب الانضمام قيد المراجعة.',{exact:false});
  await pending.waitFor();
  assert.deepEqual(await (await context.request.get(url+'/me')).json(),{...person,merchantState:'pending'});
  assert.equal(await page.getByText('إنشاء مسودة',{exact:true}).count(),0);
  await coverage.checkpoint(page);await page.reload();
  await pending.waitFor();
  await account.click();
  await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).click();
  await page.getByLabel('البريد الإلكتروني').waitFor();
  assert.equal((await context.request.get(url+'/me')).status(),401);
  console.log('PASS sandboxed Merchant self-service UI, explicit enrollment, pending role readback and logout');
 }finally{try { await coverage.finishAll(); } finally { await browser.close(); }}
}
verify().catch(e=>{console.error(e.name,e.message.split('\n')[0]);process.exitCode=1});
