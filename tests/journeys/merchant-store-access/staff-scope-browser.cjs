const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');

async function run(){
 const [url,credentials,[first,second]]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser();
 const gates=new Map();
 function gate(id){
  let release,started;
  const wait=new Promise(resolve=>{release=resolve});
  const seen=new Promise(resolve=>{started=resolve});
  gates.set(id,{wait,started});
  return {release,seen};
 }
 const old=gate(first),next=gate(second);
 try{
  const page=await browser.newPage({viewport:{width:1200,height:850}});
  let denied=false;
  await page.route('**/stores/*/staff',async route=>{
   if(route.request().method()!=='GET')return route.continue();
   const id=Number(new URL(route.request().url()).pathname.split('/')[2]);
   if(denied&&id===second)return route.fulfill({status:404,json:{error:'not found'}});
   const pending=gates.get(id);
   if(!pending)return route.continue();
   gates.delete(id);
   const response=await route.fetch();
   assert.equal(response.status(),200);
   pending.started();
   await pending.wait;
   return route.fulfill({response});
  });
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(credentials[0]);
  await page.getByLabel('كلمة المرور').fill(credentials[1]);
  await page.getByText('دخول',{exact:true}).click();
  await openMerchantSection(page,'الموظفون','متجر أول');
  await old.seen;
  await openMerchantSection(page,'الموظفون','متجر ثان');
  await next.seen;
  const oldResponse=page.waitForResponse(r=>new URL(r.url()).pathname===`/stores/${first}/staff`);
  old.release();
  assert.equal((await oldResponse).status(),200);
  assert.equal(await page.getByText('موظف #2',{exact:true}).count(),0);
  next.release();
  await page.getByText('موظف #3',{exact:true}).waitFor();
  assert.equal(await page.getByText('موظف #2',{exact:true}).count(),0);
  denied=true;
  await page.getByRole('button',{name:'تحديث الموظفين',exact:true}).click();
  await page.getByText('قائمة الموظفين غير متاحة. أعد تحميلها للتحقق من صلاحيتك.',{exact:true}).waitFor();
  assert.equal(await page.getByText('موظف #3',{exact:true}).count(),0);
  assert.equal(await page.getByRole('button',{name:'سحب الصلاحية',exact:true}).count(),0);
  assert.equal(await page.getByRole('button',{name:'حفظ صلاحية الموظف',exact:true}).isDisabled(),true);
  denied=false;
  await page.getByRole('button',{name:'تحديث الموظفين',exact:true}).click();
  await page.getByText('موظف #3',{exact:true}).waitFor();
  let committed=0;
  await page.route('**/stores/*/staff/*/revoke',async route=>{
   const response=await route.fetch();
   assert.equal(response.status(),200);
   committed++;
   await route.abort('failed');
  });
  await page.getByRole('button',{name:'سحب الصلاحية',exact:true}).click();
  await page.getByRole('button',{name:'تأكيد السحب',exact:true}).click();
  await page.getByText('تعذّر تأكيد سحب الصلاحية. راجع القائمة قبل المحاولة.',{exact:true}).waitFor();
  await page.getByText('مسحوبة',{exact:true}).waitFor();
  assert.equal(await page.getByRole('button',{name:'سحب الصلاحية',exact:true}).count(),0);
  assert.equal(committed,1);
  console.log('PASS delayed Store staff response, denied refresh, recovery and uncertain revocation');
 }finally{old.release();next.release();await browser.close()}
}
run().catch(error=>{console.error(error.stack||error);process.exitCode=1});
