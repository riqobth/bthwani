// Synthetic local roles. Credentials are supplied on stdin.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [customer,captain,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(customer,/^http:\/\/customer\.localhost:[0-9]+$/);
 assert.match(captain,/^http:\/\/captain\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  for(const width of [430,1200]){
   const c=await browser.newPage({viewport:{width,height:850}});
   await c.goto(customer);
   const destination=(page,name)=>page.getByRole('button',{name,exact:true}).and(page.locator('[aria-pressed]'));
   await destination(c,'الرئيسية').waitFor();
   assert.equal(await destination(c,'الرئيسية').getAttribute('aria-pressed'),'true');
   await destination(c,'المتاجر').click();
   assert.equal(await destination(c,'المتاجر').getAttribute('aria-pressed'),'true');
   await c.close();
   const p=await browser.newPage({viewport:{width,height:850}});
   await p.goto(captain);
   await p.getByLabel('البريد الإلكتروني').fill(email);
   await p.getByLabel('كلمة المرور').fill(password);
   await p.getByRole('button',{name:'دخول',exact:true}).click();
   await destination(p,'الحساب').waitFor();
   await destination(p,'الحساب').click();
   assert.equal(await destination(p,'الحساب').getAttribute('aria-pressed'),'true');
   await destination(p,'المهمة').click();
   assert.equal(await destination(p,'المهمة').getAttribute('aria-pressed'),'true');
   await p.close();
  }
  console.log('Customer and Captain navigation passed at narrow and wide widths');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
