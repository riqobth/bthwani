const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const root=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
 const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!root||!/^\d+$/.test(port))throw new Error('Synthetic preview configuration required');
 const [email,password]=readFileSync(root+'/customer.txt','utf8').trim().split('\n');
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  const duplicateKeys=[];
  page.on('console',message=>{if(/Encountered two children with the same key/.test(message.text()))duplicateKeys.push(message.text())});
  await page.goto('http://customer.localhost:'+port);
  await page.getByRole('button',{name:'حسابي',exact:true}).first().click();
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByText('إدارة الحساب',{exact:true}).waitFor();
  await page.getByRole('button',{name:'إدارة العناوين',exact:true}).waitFor();
  if(process.env.BTHWANI_ACCOUNT_CAPTURE)await page.screenshot({path:process.env.BTHWANI_ACCOUNT_CAPTURE});
  assert.equal(await page.getByText('تقدّم التحقق من الطلبات',{exact:true}).count(),0);
  assert.equal(await page.getByText('عناويني المحفوظة',{exact:false}).count(),0);
  assert.equal(await page.getByText('طلب تغيير محفظة الدفع التجريبية',{exact:true}).count(),0);
  await page.getByRole('button',{name:'طلباتي',exact:true}).first().click();
  await page.getByRole('button',{name:'سلاتي',exact:true}).click();
  await page.getByText('سلاتي',{exact:true}).first().waitFor();
  await page.getByRole('button',{name:'طلباتي',exact:true}).first().click();
  await page.getByRole('button',{name:'سلاتي',exact:true}).waitFor();
  await page.getByRole('button',{name:'حسابي',exact:true}).first().click();
  await page.getByText('إدارة الحساب',{exact:true}).waitFor();
  const back=()=>page.getByRole('button',{name:'العودة إلى إدارة الحساب',exact:true}).click();
  await page.getByRole('button',{name:'رصيدي',exact:true}).click();
  await page.getByText('المحفظة',{exact:true}).waitFor();
  assert.equal(await page.getByText('إيصال شحن تجريبي',{exact:true}).count(),0);
  await page.getByRole('button',{name:'عرض إيصال شحن',exact:true}).click();
  await page.getByText('إيصال شحن تجريبي',{exact:true}).waitFor();
  await page.getByRole('button',{name:'العودة إلى رصيدي',exact:true}).click();
  await back();
  for(const heading of ['الطلبات والخدمات','التسوق','الحساب والمساعدة'])
   await page.getByText(heading,{exact:true}).waitFor();
  for(const destination of ['وصل لي','نقل الركاب','الشراء من المواقع العالمية','المفضلة','تواصل معنا']){
   await page.getByRole('button',{name:destination,exact:true}).click();
   await page.getByRole('button',{name:'العودة إلى إدارة الحساب',exact:true}).waitFor();
   await page.getByRole('button',{name:'العودة إلى إدارة الحساب',exact:true}).click();
   await page.getByText('إدارة الحساب',{exact:true}).waitFor();
  }
  await page.getByRole('button',{name:'إدارة العناوين',exact:true}).click();
  await page.getByRole('button',{name:'عنوان توصيل جديد',exact:true}).waitFor();
  await back();
  await page.getByTestId('appearance-dark').click();
  await page.getByRole('button',{name:'داكن، محدد',exact:true}).waitFor();
  await page.reload();
  await page.getByTestId('appearance-dark').waitFor();
  assert.equal(await page.evaluate(()=>localStorage.getItem('bthwani.customer.color-scheme.v1')),'dark');
  await page.getByTestId('appearance-system').click();
  await page.getByRole('button',{name:'حسب الجهاز، محدد',exact:true}).waitFor();
  await page.setViewportSize({width:320,height:740});
  for(const mode of ['system','light','dark']){
   const box=await page.getByTestId('appearance-'+mode).boundingBox();
   assert.ok(box&&box.x>=0&&box.x+box.width<=320,'Appearance control must fit the narrow viewport');
  }
  await page.getByRole('button',{name:'الأمان والإشعارات',exact:true}).click();
  await page.getByRole('button',{name:'تغيير كلمة المرور',exact:true}).waitFor();
  assert.deepEqual(duplicateKeys,[]);
  console.log('PASS customer account directory, focused views, and unique React keys');
 }finally{await browser.close()}
}
verify().catch(error=>{console.error(error.message.replace(/[^\n]*password[^\n]*/gi,'[redacted]'));process.exitCode=1});
