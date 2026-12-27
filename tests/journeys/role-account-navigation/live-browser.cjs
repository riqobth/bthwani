const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const root=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
 const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!root||!/^\d+$/.test(port))throw new Error('Synthetic preview configuration required');
 const browser=await launchBrowser();
 try{
  for(const role of ['merchant','captain']){
   const page=await browser.newPage({viewport:{width:390,height:844}});
   const errors=[];
   page.on('console',message=>{if(/Encountered two children with the same key/.test(message.text()))errors.push(message.text())});
   const [email,password]=readFileSync(root+'/'+role+'.txt','utf8').trim().split('\n');
   const button=name=>page.getByRole('button',{name,exact:true});
   await page.goto('http://'+role+'.localhost:'+port);
   await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
   await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
   await button('دخول').click();
   if(role==='merchant'){
    await button('الحساب').first().click();
    await page.getByText('إدارة الحساب',{exact:true}).waitFor();
    assert.equal(await button('تغيير كلمة المرور').count(),0);
    if(process.env.BTHWANI_MERCHANT_ACCOUNT_CAPTURE){
     await page.getByRole('button',{name:'الأمان والإشعارات',exact:true}).waitFor();
     await page.waitForTimeout(500);
     await page.screenshot({path:process.env.BTHWANI_MERCHANT_ACCOUNT_CAPTURE});
    }
    await button('الأمان والإشعارات').click();
    await button('تغيير كلمة المرور').waitFor();
    await button('إغلاق').click();
    await button('الحساب').first().click();
    await page.getByTestId('appearance-dark').click();
    await page.getByRole('button',{name:'داكن، محدد',exact:true}).waitFor();
    await page.reload();
    await button('الحساب').first().click();
    await page.getByTestId('appearance-dark').waitFor();
    assert.equal(await page.evaluate(()=>localStorage.getItem('bthwani.merchant.color-scheme.v1')),'dark');
    await page.getByTestId('appearance-system').click();
    await page.getByRole('button',{name:'حسب الجهاز، محدد',exact:true}).waitFor();
   }else{
    await button('المزيد').click();
    await button('الحساب').click();
    await page.getByText('إدارة الحساب',{exact:true}).waitFor();
    assert.equal(await button('تغيير كلمة المرور').count(),0);
    if(process.env.BTHWANI_CAPTAIN_ACCOUNT_CAPTURE)await page.screenshot({path:process.env.BTHWANI_CAPTAIN_ACCOUNT_CAPTURE});
    await button('الأمان والإشعارات').click();
    await button('تغيير كلمة المرور').waitFor();
    await button('العودة إلى إدارة الحساب').click();
    await button('تغيير محفظة الدفع').waitFor();
    await page.getByTestId('appearance-dark').click();
    await page.getByRole('button',{name:'داكن، محدد',exact:true}).waitFor();
    await page.reload();
    await button('المزيد').click();
    await button('الحساب').click();
    await page.getByTestId('appearance-dark').waitFor();
    assert.equal(await page.evaluate(()=>localStorage.getItem('bthwani.captain.color-scheme.v1')),'dark');
    await page.getByTestId('appearance-system').click();
    await page.getByRole('button',{name:'حسب الجهاز، محدد',exact:true}).waitFor();
    await button('العودة إلى المهمة').click();
    await page.getByText('مركز المهمة',{exact:true}).waitFor();
   }
   assert.deepEqual(errors,[]);
   await page.close();
   console.log('PASS '+role+' account navigation');
  }
 }finally{await browser.close()}
}
verify().catch(error=>{console.error(error.message.replace(/[^\n]*password[^\n]*/gi,'[redacted]'));process.exitCode=1});
