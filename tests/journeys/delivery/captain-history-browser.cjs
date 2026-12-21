const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const fs=require('node:fs');
(async()=>{
 const [origin,[email,password],id,storeId,olderId]=JSON.parse(fs.readFileSync(0,'utf8'));
 const browser=await launchBrowser(),coverage=new BrowserCoverage();
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  await serveFixtureRole(page,origin,'captain');
  await coverage.start(page,'captain',origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByRole('button',{name:'المزيد',exact:true}).click();
  await page.getByRole('button',{name:'سجل المهام',exact:true}).click();
  await page.getByText('طلب رقم '+id+' · متجر رقم '+storeId,{exact:true}).waitFor();
  const search=page.getByLabel('البحث برقم الطلب أو المتجر في هذه الصفحة');
  await search.fill(String(id).replace(/[0-9]/g,n=>'٠١٢٣٤٥٦٧٨٩'[Number(n)]));
  await page.getByText('طلب رقم '+id+' · متجر رقم '+storeId,{exact:true}).waitFor();
  await search.fill('9007199254740991');
  await page.getByText('لا توجد مهام مطابقة في هذه الصفحة.').waitFor();
  await page.getByRole('button',{name:'مسح بحث المهام'}).click();
  await page.getByRole('button',{name:'مهام أقدم',exact:true}).click();
  await page.getByText('طلب رقم '+olderId+' · متجر رقم '+storeId,{exact:true}).waitFor();
  await page.getByRole('button',{name:'الصفحة الأحدث',exact:true}).click();
  await page.getByText('طلب رقم '+id+' · متجر رقم '+storeId,{exact:true}).waitFor();
  if(process.env.BTHWANI_CAPTAIN_HISTORY_SCREENSHOT)await page.screenshot({path:process.env.BTHWANI_CAPTAIN_HISTORY_SCREENSHOT});
  await page.getByRole('button',{name:'تحديث سجل المهام',exact:true}).click();
  await page.getByText('طلب رقم '+id+' · متجر رقم '+storeId,{exact:true}).waitFor();
  await page.getByRole('button',{name:'المهمة',exact:true}).click();
  console.log('PASS Captain completed mission history and refresh');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
})().catch(e=>{console.error(e.message);process.exitCode=1});
