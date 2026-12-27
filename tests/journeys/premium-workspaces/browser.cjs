// Verify the first useful action in each real workspace with synthetic reads.
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');

async function run(){
 const origins=JSON.parse(readFileSync(0,'utf8'));
 assert.equal(origins.length,4);
 for(const origin of origins)assert.match(origin,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const browser=await launchBrowser();
 try{
  for(const width of [320,1200])for(const [index,role] of ['customer','merchant','captain','operator'].entries()){
   if(process.env.BTHWANI_WORKSPACE_ROLE&&process.env.BTHWANI_WORKSPACE_ROLE!==role)continue;
   const page=await browser.newPage({viewport:{width,height:850},colorScheme:width===320?'dark':'light'});
   let signedIn=false,summaryFails=false,barcodeFails=true,unsettled=[];
   const capture=async()=>{if(process.env.BTHWANI_PREMIUM_SCREENSHOTS)await page.screenshot({path:`${process.env.BTHWANI_PREMIUM_SCREENSHOTS}/${role}-${width}.png`,animations:'disabled'})};
   try{
    await page.route('**/*',async route=>{
     const request=route.request(),path=new URL(request.url()).pathname;
     const json=(body,headers={})=>route.fulfill({status:200,json:body,headers});
     const fail=status=>route.fulfill({status,json:{}});
     if(request.resourceType()!=='fetch'&&request.resourceType()!=='xhr')return route.continue();
     if(path==='/self-service/login/browser')return json({id:'fixture',ui:{nodes:[{attributes:{name:'csrf_token',value:'fixture'}}]}});
     if(path==='/self-service/login'&&request.method()==='POST'){signedIn=true;return json({})}
     if(path==='/me'&&!signedIn)return fail(401);
     if(path==='/me')return json({personId:1,merchantState:'active',captainState:'active',isOperator:role==='operator'},{'X-Merchant-Context':'a'.repeat(64)});
     if(path==='/stores')return json([{id:1,name:'متجر الاختبار'}],{'X-Merchant-Context':'a'.repeat(64)});
     if(path==='/stores/1')return json({id:1,name:'متجر الاختبار'});
     if(path==='/stores/1/orders/summary')return summaryFails?fail(503):json({storeId:1,pending:2,accepted:1,ready:0,asOf:'2026-12-25T10:00:00Z'});
     if(path==='/stores/1/draft')return json({categoryId:null,name:'متجر الاختبار',city:'صنعاء',address:'شارع حدة',activity:'بقالة',stage:'published',revision:'1'});
     if(path==='/stores/1/availability')return json({acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,
      storeDeliveryEnabled:true,platformDeliveryEnabled:true,outsidePlatformHoursPolicy:'delivery_only',scheduleEnabled:false,openNow:true,timeZone:'Asia/Aden',
      weeklyHours:Array.from({length:7},()=>[]),closedDates:[],serviceAreas:[],revision:'1'});
     if(path==='/stores/1/items'||path==='/stores/1/captains')return json([]);
     if(path==='/stores/1/stock-priorities'){
      const days=Number(new URL(request.url()).searchParams.get('days'));
      return json({performance:{storeId:1,days,from:'2026-12-01T00:00:00Z',until:days===7?'2026-12-08T00:00:00Z':'2026-12-31T00:00:00Z',
       counts:{pending:2,accepted:1,ready:0,completed:0,cancelled:0,rejected:0},completedSales:[],topItems:[]},priorities:[]});
     }
     if(path==='/captain/availability')return json({revision:'1',remainingSeconds:900});
     if(path==='/orders/deliveries')return json([{orderId:12,storeId:1,revision:'1',stage:'authorized'}]);
     if(path==='/public/stores')return json([{id:1,categoryId:null,name:'متجر الاختبار',city:'صنعاء',address:'شارع حدة',activity:'بقالة',
      acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,storeDeliveryEnabled:true,
      platformDeliveryEnabled:true,scheduleEnabled:false,openNow:true,timeZone:'Asia/Aden',weeklyHours:[[],[],[],[],[],[],[]],serviceAreas:[]}]);
     if(path==='/public/service-areas')return json([]);
     if(path==='/public/marketplace-items')return barcodeFails?fail(503):json([]);
     if(path==='/public/marketplace/variable-offers')return json([]);
     if(path==='/operator/store-submissions')return json([{id:1,categoryId:null,name:'متجر الاختبار',city:'صنعاء',address:'شارع حدة',activity:'بقالة',
      stage:'submitted',revision:'1',reviewNote:''}]);
     if(path==='/operator/orders/unsettled')return json(unsettled);
     if(path==='/operator/support/cases')return json({items:[],more:false});
     if(path==='/operator/orders/expired-offer-attention')return json({asOf:'2026-12-25T10:00:00Z',items:[],more:false});
     if(path==='/operator/finance/shopping-evidence')return json({items:[],next:null});
     if(['/operator/captains','/operator/logistics/parcels','/operator/mobility/rides','/operator/content/banners'].includes(path))return json([]);
     return fail(404);
    });
    await page.goto(origins[index]);
    if(role!=='customer'){
     await page.getByLabel('البريد الإلكتروني',{exact:true}).fill('fixture@example.test');
     await page.getByLabel('كلمة المرور',{exact:true}).fill('fixture-password');
     await page.getByRole('button',{name:'دخول',exact:true}).click();
    }
    if(role==='customer'){
     await page.getByRole('button',{name:'البحث في المتاجر والمنتجات',exact:true}).click();
     const search=page.getByLabel('البحث في المتاجر',{exact:true});
     await search.waitFor();
     await capture();
     assert.ok((await search.boundingBox()).y<(await page.getByRole('tab',{name:'المنتجات',exact:true}).boundingBox()).y);
     await search.fill('اختبار');
     await page.getByTestId('market-store-1').waitFor();
     await page.getByTestId('marketplace-availability-strip').waitFor({state:'detached'});
     await page.getByRole('button',{name:'مسح البحث',exact:true}).click();
     await page.getByRole('button',{name:'العودة من البحث',exact:true}).click();
     await page.getByTestId('marketplace-availability-strip').waitFor();
     assert.equal(await page.getByRole('button',{name:'البحث بالباركود',exact:true}).count(),0);
     await page.getByRole('button',{name:'البحث في المتاجر والمنتجات',exact:true}).click();
     await page.getByRole('button',{name:'البحث بالباركود',exact:true}).click();
     await page.getByLabel('باركود المنتج',{exact:true}).fill('4006381333931');
     await page.getByRole('button',{name:'البحث عن عروض الباركود',exact:true}).click();
     await page.getByText('تعذر البحث عن العروض.',{exact:true}).waitFor();
     barcodeFails=false;
     await page.getByRole('button',{name:'إعادة المحاولة',exact:true}).click();
     await page.getByText('لا توجد عروض متاحة لهذا الباركود.',{exact:true}).waitFor();
     await page.getByRole('button',{name:'العودة إلى البحث',exact:true}).click();
     await page.getByRole('tab',{name:'تصفية',exact:true}).click();
     await page.getByText('تصفية حسب الخدمة',{exact:true}).waitFor();
     await page.getByRole('button',{name:'يستقبل الطلبات الآن',exact:true}).click();
     await page.getByRole('tab',{name:'تصفية',exact:true}).click();
     await page.getByRole('button',{name:'العودة من البحث',exact:true}).click();
     await page.getByTestId('marketplace-availability-strip').waitFor();
    }else if(role==='merchant'){
     const focus=page.getByTestId('merchant-current-orders');
     await focus.getByText('بانتظار القبول',{exact:true}).waitFor();
     await page.getByRole('button',{name:'تفاصيل المتجر والمخزون والإحصاءات',exact:true}).click();
     await page.getByText('تسمح إعدادات الاستقبال الحالية بطلبات جديدة.',{exact:true}).waitFor();
     await page.getByRole('button',{name:'إخفاء تفاصيل المتجر',exact:true}).click();
     await focus.scrollIntoViewIfNeeded();
     await capture();
     const refresh=focus.getByRole('button',{name:'تحديث أعداد الطلبات',exact:true});
     summaryFails=true;await refresh.click();
     await focus.getByText('تعذّر قراءة أعداد الطلبات. حدّث للمحاولة مجددًا.',{exact:true}).waitFor();
     summaryFails=false;await focus.getByRole('button',{name:'إعادة قراءة الطلبات',exact:true}).click();
     const pending=focus.getByRole('button',{name:'عرض الطلبات بانتظار القبول',exact:true});
     await pending.waitFor();
     const pendingRead=page.waitForRequest(r=>new URL(r.url()).pathname==='/stores/1/orders/page'&&new URL(r.url()).searchParams.get('state')==='pending');
     await pending.click();await pendingRead;
     await focus.waitFor({state:'hidden'});
    }else if(role==='captain'){
     const mission=page.getByRole('button',{name:'استلمت الطلب من المتجر',exact:true});
     await mission.waitFor();
     await capture();
     const availability=page.getByText('متاح لاستقبال العروض',{exact:true});
     await availability.waitFor();
     assert.ok((await mission.boundingBox()).y<(await availability.boundingBox()).y,'Current work must precede availability controls');
    }else{
     const work=page.getByRole('button',{name:'مراجعة المتاجر',exact:true});
     await work.waitFor();
     await page.locator('.ant-btn-primary').filter({hasText:'مراجعة المتاجر'}).waitFor();
     await page.getByRole('button',{name:'عرض المتجر',exact:true}).waitFor();
     await capture();
     assert.equal(await work.getAttribute('class').then(c=>c.includes('ant-btn-primary')),true);
     await page.getByRole('button',{name:'تسوية الطلبات',exact:true}).click();
     await page.getByText('لا توجد طلبات بانتظار التسوية',{exact:true}).waitFor();
     unsettled=[{orderId:42,storeId:1,currency:'YER',totalMinor:100,commissionBps:100}];
     const refresh=page.waitForResponse(r=>new URL(r.url()).pathname==='/operator/orders/unsettled');
     await page.getByRole('button',{name:'تحديث الرئيسية',exact:true}).click();await refresh;
     await page.getByRole('button',{name:'عرض الدفتر',exact:true}).waitFor();
     assert.equal(await page.getByRole('button',{name:'تسوية الطلبات',exact:true}).getAttribute('class').then(c=>c.includes('ant-btn-primary')),true);
     await page.getByRole('button',{name:'مراجعة المتاجر',exact:true}).click();
     await page.getByRole('button',{name:'عرض المتجر',exact:true}).waitFor();
     await page.getByRole('button',{name:'عرض المتجر',exact:true}).click();
     await page.waitForURL('**/stores/1');
     await page.getByText('تصفية على طلب المتجر رقم #1',{exact:true}).waitFor();
    }
    const overflow=await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth?null:{
     width:window.innerWidth,scrollWidth:document.documentElement.scrollWidth,
     elements:[...document.querySelectorAll('body *')].map(el=>({tag:el.tagName,cls:el.className?.toString().slice(0,100),
      left:Math.round(el.getBoundingClientRect().left),right:Math.round(el.getBoundingClientRect().right)}))
      .filter(el=>el.left < -2||el.right>window.innerWidth+2).slice(0,12)
    });
    assert.equal(overflow,null,'Horizontal page overflow '+JSON.stringify(overflow));
    console.log(`PASS ${role} workspace at ${width}px`);
   }finally{await page.close()}
  }
 }finally{await browser.close()}
}
run().catch(error=>{console.error(error);process.exitCode=1});
