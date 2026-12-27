const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');

async function run(){
 const root=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
 const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!root||!/^\d+$/.test(port))throw new Error('Synthetic preview configuration required');
 const browser=await launchBrowser();
 try{
  for(const [role,groups,destinations] of [
   ['captain',['الخدمات','العهدة والأرباح','السجل والحساب'],['التسوق العالمي','العهدة','الأرباح','سحب الأرباح','سجل المهام','المركبة','الحساب']],
   ['merchant',['إدارة المتجر','المالية','الفريق والكباتن'],['إعدادات المتجر','التسويق','الاتفاقيات والمالية','الموظفون','الكباتن']],
  ]){
   const [email,password]=readFileSync(root+'/'+role+'.txt','utf8').trim().split('\n');
   const page=await browser.newPage({viewport:{width:390,height:844}});
   try{
    await page.goto('http://'+role+'.localhost:'+port);
    const button=name=>page.getByRole('button',{name,exact:true});
    await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
    await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
    await button('دخول').click();
    await button('المزيد').waitFor({timeout:30000});
    await button('المزيد').click();
    await button('إغلاق المزيد').waitFor();
    if(process.env.BTHWANI_DIRECTORY_CAPTURE)await page.screenshot({path:process.env.BTHWANI_DIRECTORY_CAPTURE+'/'+role+'.png',animations:'disabled'});
    for(const group of groups)await page.getByText(group,{exact:true}).waitFor();
    for(const destination of destinations)await button(destination).waitFor();
    await button('إغلاق المزيد').click();
    await button('المزيد').waitFor();
    await button('المزيد').click();
    await button(destinations.at(-1)).click();
    await button('المزيد').waitFor();
    await button('إغلاق المزيد').waitFor({state:'hidden'});
    await button('المزيد').click();
    await button('إغلاق المزيد').click();
    console.log('PASS '+role+' grouped navigation, close and selection');
   }finally{await page.close()}
  }
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e.message);process.exitCode=1});
