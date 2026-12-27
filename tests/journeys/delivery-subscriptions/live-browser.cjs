const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
const {AxeBuilder}=require('@axe-core/playwright');
const {readFileSync}=require('node:fs');
const {join}=require('node:path');
const assert=require('node:assert/strict');

async function verify(){
 const directory=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
 const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!directory||!/^\d+$/.test(port))throw new Error('Synthetic preview configuration required');
 const browser=await launchBrowser();
 try{
  const login=async role=>{
   const context=await browser.newContext({viewport:role==='operator'?{width:1440,height:900}:{width:390,height:844}});
   const page=await context.newPage();
   const [email,password]=readFileSync(directory+'/'+role+'.txt','utf8').trim().split('\n');
   await page.goto('http://'+role+'.localhost:'+port);
   if(role==='customer')await page.getByRole('button',{name:'حسابي',exact:true}).first().click();
   await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
   await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
   await page.getByRole('button',{name:'دخول',exact:true}).click();
   return page;
  };
  const customer=await login('customer');
  await customer.getByRole('button',{name:'الاشتراكات',exact:true}).first().click();
  await customer.getByText('الباقة الأساسية',{exact:true}).waitFor();
  await customer.getByText('باقة بلس',{exact:true}).waitFor();
  await customer.getByText('الباقة الذهبية',{exact:true}).waitFor();
  const capture=process.env.BTHWANI_DELIVERY_CAPTURE_DIR;
  if(capture)await customer.screenshot({path:join(capture,'customer.png')});
  const audit=await new AxeBuilder({page:customer}).include('[data-testid="customer-subscriptions"]')
   .withTags(['wcag2a','wcag2aa','wcag21a','wcag21aa']).analyze();
  assert.deepEqual(audit.violations.map(v=>v.id),[]);
  const customerWrites=[];
  customer.on('request',request=>{if(!['GET','HEAD','OPTIONS'].includes(request.method()))customerWrites.push(request.url())});
  await customer.getByRole('button',{name:'مراجعة الباقة الأساسية',exact:true}).click();
  await customer.getByText('مراجعة شروط الباقة الأساسية',{exact:true}).waitFor();
  assert.equal(await customer.getByRole('button',{name:'تأكيد الاشتراك التجريبي'}).isDisabled(),true);
  await customer.getByRole('button',{name:'رجوع',exact:true}).click();
  await customer.getByRole('button',{name:'تصفح المتاجر',exact:true}).click();
  await customer.waitForURL(url=>url.searchParams.get('browse')==='1');
  assert.deepEqual(customerWrites,[]);

  const merchant=await login('merchant');
  const origin='http://merchant.localhost:'+port;
  await merchant.getByRole('button',{name:'نظرة عامة',exact:true}).waitFor();
  const response=await merchant.request.get(origin+'/stores');
  assert.equal(response.status(),200);
  const stores=await response.json();
  assert.ok(stores.length,'Synthetic Merchant Store required');
  await openMerchantSection(merchant,'التسويق',stores[0].name);
  const merchantWrites=[];
  merchant.on('request',request=>{if(!['GET','HEAD','OPTIONS'].includes(request.method()))merchantWrites.push(request.url())});
  await merchant.getByRole('button',{name:'اشتراكات التوصيل',exact:true}).click();
  await merchant.getByText('الباقة الأساسية',{exact:true}).waitFor();
  if(capture)await merchant.screenshot({path:join(capture,'merchant.png')});
  await merchant.getByRole('button',{name:'تحديث الباقات',exact:true}).click();
  await merchant.getByRole('button',{name:'العروض والكوبونات',exact:true}).click();
  await merchant.getByRole('button',{name:'الحملات',exact:true}).click();
  await merchant.getByText('حملات المتجر',{exact:true}).waitFor();
  assert.deepEqual(merchantWrites,[]);

  const operator=await login('operator');
  await openOperatorSection(operator,'اشتراكات التوصيل');
  await operator.getByText('دراسة اشتراك التوصيل',{exact:true}).waitFor();
  await operator.getByText('الباقات التجريبية المشتركة',{exact:true}).waitFor();
  await operator.getByRole('button',{name:'حفظ الباقة الأساسية'}).waitFor();
  if(capture)await operator.screenshot({path:join(capture,'operator.png')});
  await operator.getByRole('button',{name:'معاينة صفحة العميل'}).click();
  await operator.getByText('معاينة داخلية فقط').waitFor();
  await operator.getByLabel('سعر الخطة التجريبي',{exact:true}).fill('777');
  await openOperatorSection(operator,'نظرة عامة على التسويق');
  await operator.getByRole('button',{name:'فتح اشتراكات التوصيل'}).click();
  await operator.getByText('دراسة اشتراك التوصيل',{exact:true}).waitFor();
  assert.equal(await operator.getByLabel('سعر الخطة التجريبي',{exact:true}).inputValue(),'777');
  console.log('PASS Operator, Customer and Merchant delivery subscription navigation');
 }finally{await browser.close()}
}
verify().catch(error=>{console.error(error.message.replace(/[^\n]*password[^\n]*/gi,'[redacted]'));process.exitCode=1});
