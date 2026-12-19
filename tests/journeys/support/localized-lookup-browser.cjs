// Synthetic local accounts. Only read requests are made.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
async function run(){
 const [port,customer,operator]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(String(port),/^\d+$/);
 const browser=await launchBrowser();
 try{
  const login=async(role,credentials)=>{
   const page=await browser.newPage({viewport:{width:1100,height:850}});
   await page.goto(`http://${role}.localhost:${port}/${role==="customer"?"?account=1":""}`);
   await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
   await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   return page;
  }
  const c=await login('customer',customer);
  await c.getByRole('button',{name:'حسابي',exact:true}).click();
  await c.getByRole('button',{name:'دعم الطلبات والإشعارات',exact:true}).click();
  const lookup=c.getByLabel('رقم حالة الدعم',{exact:true});
  const open=c.getByRole('button',{name:'فتح الحالة بالرقم',exact:true});
  await lookup.fill('٠');
  assert.equal(await open.isDisabled(),true);
  await lookup.fill('١٢');
  assert.equal(await open.isEnabled(),true);
  const cr=c.waitForRequest(r=>r.method()==='GET'&&r.url().includes('/me/support/cases/12'));
  await open.click();await cr;
  const op=await login('operator',operator);
  await openOperatorSection(op,'دعم الطلبات');
  const search=op.getByLabel('البحث في حالات الصفحة',{exact:true});
  await search.fill('لا توجد حالة بهذا العنوان 987654321');
  await op.getByText('لا توجد حالات مطابقة في هذه الصفحة.',{exact:true}).waitFor();
  await search.fill('');
  await op.getByLabel('رقم حالة الدعم',{exact:true}).fill('۱۲');
  const or=op.waitForRequest(r=>r.method()==='GET'&&r.url().includes('/operator/support/cases/12'));
  await op.getByRole('button',{name:'فتح الحالة بالرقم',exact:true}).click();await or;
  await openOperatorSection(op,'محرر المظهر');
  await op.getByRole('tab',{name:'متجر محدد',exact:true}).click();
  const store=op.getByLabel('رقم المتجر',{exact:true});
  await store.fill('١');
  assert.equal(await op.getByRole('button',{name:'فتح المظهر',exact:true}).isEnabled(),true);
  await store.fill('9007199254740992');
  assert.equal(await op.getByRole('button',{name:'فتح المظهر',exact:true}).isDisabled(),true);
  console.log('Localized lookup controls passed');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
