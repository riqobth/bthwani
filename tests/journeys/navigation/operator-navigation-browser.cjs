// Synthetic local Operator. Credentials are supplied on stdin.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [url,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/operator\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  for(const width of [430,1200]){
   const page=await browser.newPage({viewport:{width,height:850}});
   await page.goto(url);
   await page.getByLabel('البريد الإلكتروني').fill(email);
   await page.getByLabel('كلمة المرور').fill(password);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   const open=page.getByRole('button',{name:'فتح القائمة'});
   if(width===430)await open.click();
   const menu=page.getByRole('menu');
   await menu.waitFor();
   if(width===1200&&process.env.BTHWANI_NAV_SCREENSHOT)await page.screenshot({path:process.env.BTHWANI_NAV_SCREENSHOT});
   for(const group of ['مساحة العمل','المتاجر والمحتوى','التشغيل والدعم','المالية','الحساب'])
    assert.equal(await menu.getByText(group,{exact:true}).count(),1);
   assert.equal(await menu.getByRole('menuitem').count(),12);
   await menu.getByRole('menuitem',{name:'دفتر الأستاذ',exact:true}).click();
   await page.getByRole('heading',{name:'دفتر الأستاذ',exact:true}).waitFor();
   if(width===430)await open.click();
   assert.match(await menu.getByRole('menuitem',{name:'دفتر الأستاذ',exact:true}).getAttribute('class'),/selected/);
   await page.close();
  }
  console.log('Operator grouped navigation passed at narrow and wide widths');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
