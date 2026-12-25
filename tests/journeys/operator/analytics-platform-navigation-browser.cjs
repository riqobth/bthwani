const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

(async()=>{
 const [origin,[email,password],stores]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:1280,height:800}});
  page.setDefaultTimeout(12000);
  await serveFixtureRole(page,origin,'operator');
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await openOperatorSection(page,'التحليلات');
  const follow=async(name,path,check)=>{
   try{
   const response=path?page.waitForResponse(r=>new URL(r.url()).pathname===path&&r.request().method()==='GET'):null;
   await page.getByRole('button',{name,exact:true}).click();
   const result=response?await response:null;
   if(result)assert.equal(result.status(),200);
   await check(result?await result.json():undefined);
   await page.goBack();
   await page.getByText('ملخص المنصة المباشر',{exact:true}).waitFor();
   }catch(error){throw new Error(`${name}: ${error.message} at ${page.url()}`)}
  }
  await follow('عرض المتاجر المنشورة','/operator/published-stores',async rows=>{
   assert.deepEqual(rows.map(r=>r.id),[stores[0]]);
   await page.getByRole('row').filter({hasText:'Direct published'}).waitFor();
   assert.equal(await page.getByRole('row').filter({hasText:'Pending review'}).count(),0);
  });
  await follow('عرض طلبات النشر',null,async()=>{
   await page.getByRole('row').filter({hasText:'Pending review'}).waitFor();
  });
  await follow('عرض الكباتن النشطين','/operator/captains',async rows=>{
   assert.equal(rows.length,2);
   const table=page.getByRole('row');
   await table.filter({hasText:'4'}).waitFor();
   assert.equal(await table.filter({hasText:'5'}).count(),0);
  });
  await follow('عرض الحالات المفتوحة','/operator/support/cases',async()=>{
   const panel=page.getByRole('tabpanel',{name:'دعم الطلبات'});
   await panel.getByText('Open support',{exact:true}).waitFor();
   assert.equal(await panel.getByText('Resolved support',{exact:true}).count(),0);
   await panel.getByRole('button',{name:'عرض التفاصيل',exact:true}).first().click();
   const reply=page.getByLabel('الرد',{exact:true});
   await reply.fill('Unsent operator reply');
   await openOperatorSection(page,'التحليلات');
   await page.getByRole('button',{name:'عرض الحالات المفتوحة',exact:true}).click();
   await reply.waitFor();
   assert.equal(await reply.inputValue(),'Unsent operator reply');
   await reply.fill('');
   await panel.getByText('Open support',{exact:true}).waitFor();
  });
  await follow('عرض طلبات التسوية','/operator/orders/unsettled',async()=>{
   const region=page.getByRole('region',{name:'طلبات مكتملة بانتظار التسوية'});
   await region.waitFor();
   await region.getByText('9974001',{exact:true}).waitFor();
  });
  console.log('PASS five platform actions open their matching operational views');
 }finally{await browser.close()}
})().catch(error=>{console.error(error.message);process.exitCode=1});
