const assert=require('node:assert/strict'),fs=require('node:fs');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||require('node:path').join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE;
const axe=process.env.BTHWANI_AXE_PATH;
if(!state||!axe)throw Error('Provide BTHWANI_SYNTHETIC_STATE and BTHWANI_AXE_PATH');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+role+'.localhost:'+(process.env.BTHWANI_PORT||'60279');
 const [identifier,password]=fs.readFileSync(state+'/'+role+'.txt','utf8').trim().split('\n');
 const flow=await(await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(response.ok()||response.status()===303);
 return {context,origin,page:await context.newPage()};
}
async function audit(page){
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await page.addScriptTag({path:axe});
 const violations=await page.evaluate(async()=> (await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>({id:v.id,nodes:v.nodes.map(n=>({target:n.target,html:n.html}))})));
 assert.deepEqual(violations,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  for(const role of ['operator','merchant']){
   const {page,origin}=await login(browser,role);
   let current=null,conflict=false,requests=[];
   const pattern=role==='operator'?'**/promotions/loyalty/platform-program':'**/stores/*/loyalty-program';
   await page.route(pattern,async route=>{
    const request=route.request(),store=role==='merchant'?Number(new URL(request.url()).pathname.split('/')[2]):null;
    if(request.method()==='GET') return route.fulfill({status:current?200:404,json:current||{}});
    if(request.method()==='PUT'){
     const body=request.postDataJSON();requests.push(body);
     if(conflict){conflict=false;return route.fulfill({status:409,json:{}})}
     current={id:1,requestId:body.requestId,programScope:role==='merchant'?'store':'platform',storeId:store,revision:body.expectedRevision+1,active:body.active,currency:body.currency,pointsPerUnit:body.pointsPerUnit,eligibleMinorPerUnit:body.eligibleMinorPerUnit,eligibleStoreIds:body.eligibleStoreIds,fundingParty:body.fundingParty,createdAt:'2026-12-30T10:00:00Z'};
     return route.fulfill({status:200,json:current});
    }
    return route.continue();
   });
   await page.goto(origin+(role==='operator'?'/#/promotions':'/?section=promotions'));
   if(role==='operator'){
    await page.getByLabel('المتاجر المؤهلة').waitFor({timeout:60000});
    await page.getByLabel('المتاجر المؤهلة').click();
    await page.locator('.ant-select-dropdown .ant-select-item-option').first().click();
    await page.keyboard.press('Escape');
    await page.getByLabel('العملة',{exact:true}).fill('YER');
    await page.getByLabel('عدد النقاط لكل وحدة').fill('1');
    await page.getByLabel('قيمة الوحدة بالوحدة النقدية الصغرى').fill('1000');
   }else{
    await page.getByRole('button',{name:'الولاء',exact:true}).click({timeout:60000});
    await page.getByText('قواعد ولاء المتجر').waitFor();
    await page.getByLabel('العملة',{exact:true}).fill('YER');
    await page.getByLabel('عدد النقاط لكل وحدة').fill('1');
    await page.getByLabel('قيمة الوحدة بالوحدة النقدية الصغرى').fill('1000');
   }
   await audit(page);
   await page.getByRole('button',{name:'حفظ وتفعيل البرنامج'}).click();
   await page.getByText('تم حفظ القواعد.').waitFor();
   // A stale write must offer a fresh read before another edit.
   conflict=true;
   await page.getByLabel('عدد النقاط لكل وحدة').fill('2');
   await page.getByRole('button',{name:'حفظ وتفعيل البرنامج'}).click();
   await page.getByRole('button',{name:'إعادة تحميل البرنامج'}).click();
   await page.getByRole('button',{name:'إيقاف القواعد'}).click();
   await page.getByText('البرنامج متوقف').waitFor();
   assert.equal(requests.length,3);
   await page.close();
  }
  console.log('PASS browser editor interaction and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
