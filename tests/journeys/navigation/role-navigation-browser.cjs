// Synthetic local roles. Credentials are supplied on stdin.
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
async function run(){
 const [customer,captain,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(customer,/^http:\/\/customer\.localhost:[0-9]+$/);
 assert.match(captain,/^http:\/\/captain\.localhost:[0-9]+$/);
 const browser=await launchBrowser();
 const {themes}=await import('../../../packages/design-tokens/src/index.ts');
 const expectedCanvas=mode=>'rgb('+themes[mode].canvas.slice(1).match(/../g).map(channel=>Number.parseInt(channel,16)).join(', ')+')';
 async function assertCanvas(page,anchor,mode){
  const element=await anchor.elementHandle();
  await page.waitForFunction(({element,canvas})=>{
   for(let current=element;current;current=current.parentElement){
    if(getComputedStyle(current).backgroundColor===canvas)return true;
   }
   return false;
  },{element,canvas:expectedCanvas(mode)},{timeout:4000});
 }
 try{
  const destination=(page,name)=>page.getByRole('button',{name,exact:true}).and(page.locator('[aria-pressed]'));
  const customerLabels=['الرئيسية','المتاجر','المفضلة','طلباتي','السلة','حسابي','مناطق التوصيل'];
  for(const {width,colorScheme} of [
   {width:320,colorScheme:'light'},{width:430,colorScheme:'dark'},
   {width:849,colorScheme:'light'},{width:850,colorScheme:'light'},
   {width:900,colorScheme:'dark'},{width:1200,colorScheme:'light'},
  ]){
   const c=await browser.newPage({viewport:{width,height:850},colorScheme});
   try{
    await c.goto(customer);
    await destination(c,'الرئيسية').waitFor();
    await c.evaluate(()=>document.fonts.ready.then(()=>undefined));
    for(const label of customerLabels){
     const button=c.getByRole('button',{name:label,exact:true});
     const box=await button.boundingBox();
     assert.ok(box&&box.x>=-1&&box.x+box.width<=width+1,
      width+'px '+colorScheme+' Customer '+label+' clipped: '+JSON.stringify(box));
    }
    assert.equal(await destination(c,'الرئيسية').getAttribute('aria-pressed'),'true');
    await assertCanvas(c,destination(c,'الرئيسية'),colorScheme);
    if(width===850){
     await c.emulateMedia({colorScheme:'dark'});
     await assertCanvas(c,destination(c,'الرئيسية'),'dark');
     assert.equal(await destination(c,'الرئيسية').getAttribute('aria-pressed'),'true');
     await c.getByTestId(/^market-store-/).first().waitFor();
     const categoryChip=c.locator('button[aria-pressed="false"]').filter({hasNotText:/الرئيسية|المتاجر|المفضلة|طلباتي|السلة|حسابي|الكل|الترتيب الافتراضي|حسب الاسم|المتاح أولاً/}).first();
     if(await categoryChip.count()){
      const name=(await categoryChip.textContent())?.trim()??'';
      await categoryChip.click();
      await c.locator('button[aria-pressed="true"]').filter({hasText:name}).waitFor();
      const clear=c.getByRole('button',{name:'إلغاء التصفية',exact:true});
      await clear.waitFor();
      await clear.click();
     }
    }
    await destination(c,'المتاجر').focus();
    await c.keyboard.press('Enter');
    assert.equal(await destination(c,'المتاجر').getAttribute('aria-pressed'),'true');
    await c.getByRole('button',{name:'مناطق التوصيل',exact:true}).click();
    await c.waitForURL(url=>url.searchParams.get('browse')==='1'&&url.searchParams.get('location')==='1');
   }finally{await c.close()}
  }
  for(const width of [320,1200]){
   const p=await browser.newPage({viewport:{width,height:850},colorScheme:width===320?"dark":"light"});
   await p.goto(captain);
   await p.getByLabel('البريد الإلكتروني').fill(email);
   await p.getByLabel('كلمة المرور').fill(password);
   if(width===1200)await p.getByLabel('كلمة المرور').press('Enter');
   else await p.getByRole('button',{name:'دخول',exact:true}).click();
   await p.getByText('المهمة الحالية',{exact:true}).waitFor();
   await assertCanvas(p,destination(p,'المهمة'),width===320?'dark':'light');
   if(width===320){
    await destination(p,'المزيد').click();
    await destination(p,'سجل المهام').click();
    const back=p.getByRole('button',{name:'العودة إلى المهمة',exact:true});
    const box=await back.boundingBox();
    assert.ok(box&&box.height>=44,'Captain return target must be at least 44 CSS pixels high: '+JSON.stringify(box));
    await back.focus();
    await p.keyboard.press('Enter');
    await destination(p,'المهمة').and(p.locator('[aria-pressed="true"]')).waitFor();
   }
   if(width===320)await destination(p,'المزيد').click();
   await destination(p,'الحساب').waitFor();
   await destination(p,'الحساب').click();
   if(width===320){
    await destination(p,'المزيد').and(p.locator('[aria-pressed="true"]')).waitFor();
    await destination(p,'المزيد').click();
   }
   await destination(p,'الحساب').and(p.locator('[aria-pressed="true"]')).waitFor();
   if(width===1200){
    await p.waitForURL(url=>url.searchParams.get('page')==='account');
    await p.reload();
    await destination(p,'الحساب').and(p.locator('[aria-pressed="true"]')).waitFor();
   }
   await destination(p,'المهمة').click();
   await destination(p,'المهمة').and(p.locator('[aria-pressed="true"]')).waitFor();
   if(width===1200)await p.waitForURL(url=>url.searchParams.get('page')===null);
   await p.close();
  }
  console.log('Customer and Captain navigation passed at narrow and wide widths');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e);process.exitCode=1});
