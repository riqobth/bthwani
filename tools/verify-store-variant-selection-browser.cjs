const { screenshotPath } = require('./browser-artifacts.cjs');
// Verify the real Customer variant sheet with an isolated synthetic related-offer projection.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe)throw Error('Provide synthetic state and axe path');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:390,height:844},reducedMotion:'reduce'});
  const origin='http://customer.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'customer.txt'),'utf8').trim().split('\n');
  const flow=await(await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(node=>node.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();page.setDefaultTimeout(60000);
  let anchor;
  await page.route('**/public/stores/1/items**',async route=>{
   const url=new URL(route.request().url());
   if(url.searchParams.has('relatedTo')){
    assert.ok(anchor,'The Store offer must load before options');
    const options=[
     {...anchor,hasOptions:undefined,productTitle:anchor.title,optionLabel:'رغيف صغير'},
     {...anchor,id:anchor.id+1000,title:'رغيف كبير',priceMinor:anchor.priceMinor+250,hasOptions:undefined,productTitle:anchor.title,optionLabel:'رغيف كبير'},
     {...anchor,id:anchor.id+2000,title:'عائلة',priceMinor:anchor.priceMinor+500,hasOptions:undefined,productTitle:anchor.title,optionLabel:'حجم عائلي'},
    ].map(item=>{const value={...item};delete value.hasOptions;return value;});
    await route.fulfill({status:200,contentType:'application/json',body:JSON.stringify(options)});return;
   }
   const response=await route.fetch();const rows=await response.json();
   assert.ok(response.ok()&&rows.length,'The synthetic Store must publish an offer');
   anchor={...rows[0]};rows[0]={...anchor,hasOptions:true};
   await route.fulfill({response,json:rows});
  });
  await page.goto(origin+'/store/1');
  await page.getByRole('button',{name:/عرض خيارات/}).first().click();
  const optionRows=page.locator('[data-testid^="store-product-option-"]');
  await optionRows.nth(2).waitFor();
  await page.getByRole('dialog',{name:'الخيارات المتاحة'}).waitFor();
  const addButtons=page.getByRole('button',{name:/^إضافة .* إلى السلة بسعر /});
  assert.equal(await addButtons.count(),3,'Each option needs an individually named add action');
  const ariaNames=await addButtons.evaluateAll(elements=>elements.map(element=>element.getAttribute('aria-label')));
  assert.equal(new Set(ariaNames).size,3,'Variant action names must distinguish the available options');
  assert.ok(ariaNames.every(name=>name&&/رغيف صغير|رغيف كبير|حجم عائلي/.test(name)));
  await optionRows.nth(2).getByRole('button',{name:/^إضافة حجم عائلي إلى السلة بسعر /}).click();
  await optionRows.nth(2).getByText('1',{exact:true}).waitFor();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.locator('[aria-modal="true"][role="dialog"]').waitFor();
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=>(await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(item=>({id:item.id,nodes:item.nodes.map(node=>({target:node.target,html:node.html,summary:node.failureSummary}))})));
  assert.deepEqual(violations,[],JSON.stringify(violations));
  await page.screenshot({path:screenshotPath('bthwani-store-variant-selection-mobile.png'),fullPage:true});
  console.log('PASS mobile RTL variant sheet, unique option-specific action names, and axe. Visible action remains one tap per option.');
 }finally{await browser.close()}
})().catch(error=>{console.error(error.message);process.exitCode=1});
