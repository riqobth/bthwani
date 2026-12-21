const {openOperatorSection}=require('../_shared/operator-navigation.cjs');
// Run with synthetic Operator credentials on stdin against the local live profile.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const {operator,origin='http://operator.localhost:60279'}=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/(operator\.localhost|127\.0\.0\.1):[0-9]+$/);
 const browser=await launchBrowser();
 let page,fixture;
 try{
  page=await browser.newPage({viewport:{width:2400,height:1200}});
  await page.addInitScript(()=>window.addEventListener('message',e=>{
   if(e.data?.type==='bthwani:appearance-preview')window.__appearanceTest=e.data.value;
  }));
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(operator[0]);
  await page.getByLabel('كلمة المرور').fill(operator[1]);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await openOperatorSection(page,'محرر المظهر');
  const panel=page.getByRole('region',{name:'التطبيقات',exact:true});
  await panel.getByLabel('اللون بصيغة HEX').waitFor();
  const frame=page.frameLocator('iframe[title="معاينة التطبيق"]');
  await frame.locator('body').waitFor({timeout:60000});
  await page.getByText('بانتظار اتصال التطبيق بالمعاينة.').waitFor({state:'hidden',timeout:60000});
  const published=await (await page.request.get(origin+'/appearance/apps/customer')).json();
  const headers={Origin:origin};
  const created=await page.request.post(origin+'/operator/content/banners',{headers,data:{
   title:'لافتة اختبار المعاينة '+require('node:crypto').randomUUID(),subtitle:'',ctaLabel:'تصفح',targetRoute:'browse',tone:'accent',status:'draft',sortOrder:0
  }});
  fixture=await created.json();
  assert.equal(created.status(),201,'create synthetic draft');
  await panel.getByRole('button',{name:'إعادة تحميل اللافتات'}).click();
  await panel.getByRole('combobox',{name:'اللافتة',exact:true}).click();
  await page.locator('.ant-select-dropdown:visible').getByText(fixture.title,{exact:true}).click();
  await panel.getByLabel('عنوان اللافتة').fill('عنوان معاينة مؤقت');
  await frame.getByText('عنوان معاينة مؤقت',{exact:true}).waitFor({timeout:30000});
  const banners=await (await page.request.get(origin+'/operator/content/banners')).json();
  assert.equal(banners.find(b=>b.id===fixture.id).status,'draft','preview must not publish banner');

  await panel.getByRole('button',{name:'نص تجريبي · Cairo',exact:true}).click();
  await panel.getByLabel('اللون بصيغة HEX').fill('#2455E6');
  await frame.locator('body').evaluate(async body=>{
   await document.fonts.ready;
   return body.textContent;
  });
  const customerFrame=page.frames().find(f=>f.url().includes('customer.localhost'));
  assert.ok(customerFrame,'customer frame exists');
  await customerFrame.waitForFunction(()=>window.__appearanceTest?.accent==='#2455E6'&&window.__appearanceTest?.font==='cairo',null,{timeout:30000});
  await customerFrame.waitForFunction(()=>Array.from(document.querySelectorAll('[style]')).some(el=>
   getComputedStyle(el).fontFamily.includes('Cairo')),null,{timeout:30000});
  const writes=[];
  customerFrame.on('request',r=>{if(!['GET','HEAD','OPTIONS'].includes(r.method()))writes.push(r.url())});
  await frame.getByRole('button',{name:'زيارة المتجر'}).click();
  await frame.getByText('خبز طازج',{exact:true}).waitFor({timeout:10000});
  await frame.getByRole('button',{name:'إضافة خبز طازج'}).click();
  await frame.getByRole('button',{name:/السلة/}).first().click();
  await frame.getByText(/الإجمالي/).waitFor();
  assert.deepEqual(writes,[],'interactive preview must not issue writes');
  await page.getByRole('button',{name:'إعادة التجربة'}).click();
  await frame.getByRole('button',{name:'زيارة المتجر'}).waitFor();
  await page.getByText('جوال',{exact:true}).click();
  await page.getByRole('combobox',{name:'شاشة المعاينة'}).click();
  await page.locator('.ant-select-dropdown:visible').getByText('الطلبات',{exact:true}).click();
  await frame.locator('body').waitFor({timeout:60000});
  await page.getByText('بانتظار اتصال التطبيق بالمعاينة.').waitFor({state:'hidden',timeout:60000});
  await page.getByText('داكن',{exact:true}).click();
  const ordersFrame=page.frames().find(f=>f.url().includes('customer.localhost'));
  assert.ok(ordersFrame);
  await ordersFrame.waitForFunction(()=>window.__appearanceTest?.scheme==='dark',null,{timeout:30000});
  for(const [label,host] of [['تطبيق التاجر','merchant.localhost'],['تطبيق الكابتن','captain.localhost'],['لوحة المشغل','operator.localhost']]){
   await panel.getByRole('combobox',{name:'التطبيق',exact:true}).click();
   await page.locator('.ant-select-dropdown:visible').getByText(label,{exact:true}).click();
   await page.waitForFunction(h=>document.querySelector('iframe[name="appearance-preview"]')?.getAttribute('src')?.includes(h),host,{timeout:60000});
   let roleFrame;
   for(let i=0;i<600;i++){
    roleFrame=page.frames().find(f=>f.name()==='appearance-preview'&&f.url().includes(host));
    if(roleFrame)break;
    await new Promise(resolve=>setTimeout(resolve,100));
   }
   assert.ok(roleFrame,'preview frame for '+host);
   await roleFrame.waitForFunction(()=>!!window.__appearanceTest?.accent,null,{timeout:30000});
  }
  const actual=await (await page.request.get(origin+'/appearance/apps/customer')).json();
  assert.deepEqual(actual,published,'preview must not publish');
  console.log('PASS live preview handshake, viewport, navigation and unchanged publication');
 }catch(error){
  for(const f of page?.frames()??[])if(f.name()==='appearance-preview')console.error('Preview text:', (await f.locator('body').innerText().catch(()=>'unavailable')).slice(0,1200));
  throw error;
 }finally{
  try{
   if(page&&fixture){
    const response=await page.request.patch(origin+'/operator/content/banners/'+fixture.id,{headers:{Origin:origin},data:{
     revision:fixture.revision,title:fixture.title,subtitle:fixture.subtitle,ctaLabel:fixture.ctaLabel,
     targetRoute:fixture.targetRoute,tone:fixture.tone,status:'archived',sortOrder:fixture.sortOrder
    }});
    assert.equal(response.status(),200,'archive synthetic fixture');
   }
  }finally{await browser.close()}
 }
}
run().catch(e=>{console.error(e);process.exitCode=1});
