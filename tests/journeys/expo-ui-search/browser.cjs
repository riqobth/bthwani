// Exercises the real Expo Web screens against synthetic, read-only responses.
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');

async function run(){
 const origins=JSON.parse(readFileSync(0,'utf8'));
 assert.equal(origins.length,3);
 for(const origin of origins)assert.match(origin,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  for(const width of [320,430,1200])for(const [index,role] of ['customer','merchant','captain'].entries()){
   const page=await browser.newPage({viewport:{width,height:850},colorScheme:width===320?'dark':'light'});
   let signedIn=false;
   try{
    await page.route('**/*',async route=>{
     const request=route.request(),path=new URL(request.url()).pathname;
     const json=(body,headers={})=>route.fulfill({status:200,json:body,headers});
     if(path==='/self-service/login/browser')return json({id:'fixture',ui:{nodes:[{attributes:{name:'csrf_token',value:'fixture'}}]}});
     if(path==='/self-service/login'&&request.method()==='POST'){signedIn=true;return json({})}
     if((path==='/me'||path==='/stores')&&!signedIn)return route.fulfill({status:401,json:{}});
     if(path==='/me')return json({personId:1,merchantState:'active',captainState:'active',isOperator:false},{'X-Merchant-Context':'a'.repeat(64)});
     if(path==='/stores')return json([{id:1,name:'متجر الاختبار'},{id:2,name:'متجر آخر'}],{'X-Merchant-Context':'a'.repeat(64)});
     if(path==='/captain/mission-history')return json({items:[{orderId:12,storeId:1,completedAt:'2026-12-20T10:00:00Z'},
      {orderId:11,storeId:2,completedAt:'2026-12-19T10:00:00Z'}],more:false});
     if(path==='/public/stores'){
      const store={city:'صنعاء',address:'شارع حدة',activity:'بقالة',acceptingOrders:true,pauseReason:'',
       pickupEnabled:true,deliveryEnabled:true,storeDeliveryEnabled:true,platformDeliveryEnabled:true,
       scheduleEnabled:false,openNow:true,timeZone:'Asia/Aden',weeklyHours:[[],[],[],[],[],[],[]],serviceAreas:[]};
      return json([{...store,id:1,name:'متجر الاختبار'},{...store,id:2,name:'متجر آخر'}]);
     }
     if(path==='/public/service-areas')return json([]);
     return route.continue();
    });
    await page.goto(origins[index]+(role==='captain'?'/?page=history':'/'));
    if(role!=='customer'){
     await page.getByLabel('البريد الإلكتروني',{exact:true}).fill('fixture@example.test');
     await page.getByLabel('كلمة المرور',{exact:true}).fill('fixture-password');
     await page.getByRole('button',{name:'دخول',exact:true}).click();
    }
    if(role==='merchant'){
     await page.getByRole('button',{name:'تغيير المتجر',exact:true}).click();
     await page.getByRole('button',{name:'إدارة متاجري',exact:true}).click();
    }
    const label={customer:'البحث في المتاجر',merchant:'البحث في المتاجر المصرح بها',captain:'البحث برقم الطلب أو المتجر في هذه الصفحة'}[role];
    const search=page.getByLabel(label,{exact:true});
    await search.waitFor({timeout:45000});
    if(role==='customer'){
     const hero=page.getByText('اكتشف متاجرك القريبة',{exact:true});
     await hero.waitFor();
     assert.ok((await search.boundingBox()).y<(await hero.boundingBox()).y,'Search must precede the hero');
    }
    await search.focus();
    await search.fill(role==='captain'?'١٢':'اختبار');
    assert.equal(await search.inputValue(),role==='captain'?'١٢':'اختبار');
    if(role==='captain'){
     await page.getByText('طلب رقم 12 · متجر رقم 1',{exact:true}).waitFor();
     assert.equal(await page.getByText('طلب رقم 11 · متجر رقم 2',{exact:true}).count(),0);
     await page.getByRole('button',{name:'مسح بحث المهام'}).click();
     assert.equal(await search.inputValue(),'');
     await page.getByText('طلب رقم 11 · متجر رقم 2',{exact:true}).waitFor();
    }else if(role==='customer'){
     await page.getByText('اكتشف متاجرك القريبة',{exact:true}).waitFor({state:'detached'});
     await page.getByTestId('market-store-1').waitFor();
     await search.fill('اختبار');
     await page.getByTestId('market-store-1').waitFor();
     await page.getByTestId('market-store-2').waitFor({state:'detached'});
     await page.getByRole('button',{name:'مسح البحث',exact:true}).click();
     assert.equal(await search.inputValue(),'');
     await page.getByText('اكتشف متاجرك القريبة',{exact:true}).waitFor();
     await page.getByTestId('market-store-2').waitFor();
    }else{
     await page.getByRole('button',{name:'متجر الاختبار',exact:true}).waitFor();
     await page.getByRole('button',{name:'متجر آخر',exact:true}).waitFor({state:'detached'});
     await page.getByRole('button',{name:'مسح البحث',exact:true}).click();
     assert.equal(await search.inputValue(),'');
     await page.getByRole('button',{name:'متجر آخر',exact:true}).waitFor();
    }
    await search.fill('99999');
    const clear=page.getByRole('button',{name:role==='captain'?'مسح بحث المهام':'مسح البحث',exact:true});
    await clear.focus();await clear.press('Enter');
    assert.equal(await search.inputValue(),'');
    assert.equal(await search.evaluate(el=>document.activeElement===el),true,'Clearing must return focus to search');
    if(process.env.BTHWANI_EXPO_UI_SCREENSHOTS)await search.screenshot({path:`${process.env.BTHWANI_EXPO_UI_SCREENSHOTS}/${role}-${width}.png`});
    console.log(`PASS ${role} search at ${width}px`);
   }finally{await page.close()}
  }
 }finally{await browser.close()}
}
run().catch(error=>{console.error(error);process.exitCode=1});
