// Exercise the actual isolated preview components from the qualified Web builds.
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

(async()=>{
 const [origin]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser(), coverage=new BrowserCoverage();
 try{
  for(const role of ['customer','merchant','captain','operator']){
   const page=await browser.newPage({viewport:{width:1280,height:1000}});
   await serveFixtureRole(page,origin,role);
   const writes=[];
   page.on('request',r=>{if(!['GET','HEAD','OPTIONS'].includes(r.method()))writes.push(new URL(r.url()).pathname)});
   await page.route(origin+'/__appearance_fixture',r=>r.fulfill({
    contentType:'text/html',
    body:'<iframe title="preview" name="appearance-preview" sandbox="allow-scripts allow-same-origin" style="width:1100px;height:900px" src="/?appearancePreview=1"></iframe>'
   }));
   await coverage.start(page,role,origin);
   await page.goto(origin+'/__appearance_fixture');
   const frame=page.frameLocator('iframe');
   await frame.getByText(/تجربة ببيانات اصطناعية/).first().waitFor();
   if(process.env.BTHWANI_DESIGN_CAPTURE_DIR){
    const preview=page.frames().find(f=>f.name()==='appearance-preview');
    await preview.evaluate(()=>document.fonts.ready);
    await page.locator('iframe').screenshot({path:require('node:path').join(process.env.BTHWANI_DESIGN_CAPTURE_DIR,role+'.png')});
    await page.emulateMedia({colorScheme:'dark'});
    await preview.waitForTimeout(350);
    await page.locator('iframe').screenshot({path:require('node:path').join(process.env.BTHWANI_DESIGN_CAPTURE_DIR,role+'-dark.png')});
    await page.emulateMedia({colorScheme:'light'});
   }
   assert.equal(await frame.getByLabel('البريد الإلكتروني').count(),0,role+' preview must not render login');
   console.log('PASS embedded fixture entered '+role);
   if(role==='customer'){
    await page.locator('iframe').evaluate(el=>{el.src='/?appearancePreview=1&account=1'});
    await frame.getByRole('button',{name:/^اختيار موقع التصفح/}).click();
    await frame.getByRole('button',{name:'عدن · منطقة التجربة',exact:true}).click();
    await frame.getByText('إدارة الحساب',{exact:true}).waitFor();
    await frame.getByRole('button',{name:/^اختيار موقع التصفح · عدن/}).waitFor();
    await frame.getByRole('button',{name:'رصيدي',exact:true}).click();
    await frame.getByText('المحفظة',{exact:true}).waitFor();
    await frame.getByRole('button',{name:'العودة إلى إدارة الحساب',exact:true}).click();
    await frame.getByRole('button',{name:'إدارة العناوين',exact:true}).click();
    await frame.getByText('العناوين',{exact:true}).waitFor();
    await frame.getByRole('button',{name:'العودة إلى إدارة الحساب',exact:true}).click();
    await frame.getByRole('button',{name:'مظهر التطبيق',exact:true}).click();
    await frame.getByText('يمكن تغيير وضع المعاينة من إعدادات المشغّل.',{exact:true}).waitFor();
    await page.locator('iframe').evaluate(el=>{el.src='/?appearancePreview=1'});
    await frame.getByRole('button',{name:/^اختيار موقع التصفح/}).click();
    await frame.getByRole('button',{name:'عدن · منطقة التجربة',exact:true}).click();
    await frame.getByRole('button',{name:/^اختيار موقع التصفح · عدن/}).waitFor();
    await frame.getByRole('button',{name:'الرئيسية',exact:true}).first().click();
    await frame.getByRole('button',{name:'إضافة للمفضلة',exact:true}).click();
    await frame.getByRole('button',{name:'إزالة من المفضلة',exact:true}).waitFor();
    await frame.getByRole('button',{name:'زيارة المتجر',exact:true}).click();
    await frame.getByText('خبز طازج',{exact:true}).waitFor();
    await frame.getByRole('button',{name:'إضافة خبز طازج'}).click();
    await frame.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
    await frame.getByText('خبز طازج × 1',{exact:true}).waitFor();
    await frame.getByRole('button',{name:'إغلاق الفاتورة',exact:true}).click();
    await frame.getByRole('button',{name:'إزالة خبز طازج من السلة',exact:true}).click();
    await frame.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
    await frame.getByText('السلة فارغة.',{exact:true}).waitFor();
    await frame.getByRole('button',{name:'إغلاق الفاتورة',exact:true}).click();
    await frame.getByRole('button',{name:'العودة إلى المتاجر',exact:true}).click();
    await frame.getByRole('button',{name:'زيارة المتجر',exact:true}).waitFor();
    await page.locator('iframe').evaluate(el=>{el.src='/?appearancePreview=1&previewStore=1'});
    await frame.getByText(/شارع تجريبي/).waitFor();
    const pickup=frame.getByRole('button',{name:'الاستلام من المتجر',exact:true});
    await pickup.waitFor();
    assert.equal(await pickup.getAttribute('aria-pressed'),'true');
    assert.equal(await frame.getByRole('button',{name:'التوصيل',exact:true}).count(),0);
    await frame.getByRole('button',{name:/عرض توزيع التقييمات/}).click();
    await frame.getByText('تقييمات العملاء',{exact:true}).waitFor();
    await frame.getByRole('button',{name:'إغلاق',exact:true}).click();
    await frame.getByRole('button',{name:/الخريطة/}).click();
    await frame.getByText('فتح الخرائط الخارجية غير مفعّل في المعاينة.',{exact:true}).waitFor();
    await frame.getByRole('button',{name:'إلغاء',exact:true}).click();
    await frame.getByRole('button',{name:'المفضلة',exact:true}).click();
    await frame.getByText('لا توجد منتجات مفضلة في المعاينة.',{exact:true}).waitFor();
    await frame.getByRole('button',{name:'كل المنتجات',exact:true}).click();
    await frame.getByRole('button',{name:'البحث في المنتجات',exact:true}).click();
    await frame.getByLabel('عبارة بحث منتجات المتجر',{exact:true}).fill('حليب');
    assert.equal(await frame.getByText('خبز طازج',{exact:true}).count(),0);
    await frame.getByRole('button',{name:'عرض فاتورة المتجر',exact:true}).click();
    await frame.getByText('السلة فارغة.',{exact:true}).waitFor();
   }else if(role==='merchant'){
    const price=frame.getByLabel('سعر المنتج التجريبي',{exact:true});
    await price.fill('غير صالح');
    await frame.getByText('أدخل سعرًا صحيحًا',{exact:true}).waitFor();
    await price.fill('٥٠٠');
    await frame.getByText('أدخل سعرًا صحيحًا',{exact:true}).waitFor({state:'hidden'});
    await frame.getByRole('button',{name:'الطلبات',exact:true}).click();
    await frame.getByText('لا توجد بيانات شخصية في هذه التجربة.',{exact:true}).waitFor();
   }else if(role==='captain'){
    await frame.getByRole('button',{name:'قبول المهمة',exact:true}).click();
    await frame.getByRole('button',{name:'محاكاة إذن المتجر',exact:true}).click();
    await frame.getByRole('button',{name:'استلمت الطلب من المتجر',exact:true}).click();
    await frame.getByText('تواصل مع المتجر وتحقق من نقطة الاستلام واستلام الطلب فعليًا قبل المتابعة.',{exact:true}).waitFor();
    await frame.getByRole('button',{name:'أكدت الموقع مع المتجر واستلمت الطلب',exact:true}).click();
    await frame.getByText(/سلّم الطلب للعميل/).waitFor();
    await frame.getByRole('button',{name:'إعادة المهمة التجريبية',exact:true}).click();
    await frame.getByRole('button',{name:'قبول المهمة',exact:true}).waitFor();
   }else{
    await frame.getByRole('heading',{name:'الرئيسية',exact:true}).waitFor();
    await frame.getByRole('menuitem',{name:'المالية',exact:true}).click();
    await frame.getByRole('menuitem',{name:'دفتر الأستاذ',exact:true}).click();
    await frame.getByRole('heading',{name:'دفتر الأستاذ',exact:true}).waitFor();
   }
   assert.deepEqual(writes,[],'synthetic preview must not send a mutation');
   await coverage.finish(page);
   await page.close();
  }
  console.log('PASS four actual embedded preview components, local interactions and no writes');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
})().catch(e=>{console.error(e.stack||e.message);process.exitCode=1});
