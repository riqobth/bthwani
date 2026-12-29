// Creates and publishes a synthetic Store in the local development profile only.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {randomUUID}=require('node:crypto');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH;
if(!state||!axe)throw Error('Provide synthetic state and axe path');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+role+'.localhost:'+(process.env.BTHWANI_PORT||'60279');
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await(await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(response.ok()||response.status()===303);
 return {context,origin};
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const merchant=await login(browser,'merchant'),operator=await login(browser,'operator');
  const list=await merchant.context.request.get(merchant.origin+'/stores');
  const headers={Origin:merchant.origin,Referer:merchant.origin+'/', 'X-Merchant-Context':list.headers()['x-merchant-context']};
  assert.ok(headers['X-Merchant-Context']);
  const name='متجر تحقق نشر الموقع '+randomUUID().slice(0,8);
  const created=await merchant.context.request.post(merchant.origin+'/stores',{headers,data:{name,requestId:randomUUID()}});
  assert.equal(created.status(),200);
  const {id}=await created.json(),endpoint=merchant.origin+'/stores/'+id+'/draft';
  const draft=await(await merchant.context.request.get(endpoint,{headers})).json();
  const categories=await(await merchant.context.request.get(merchant.origin+'/discovery-categories')).json();
  const category=(categories.items||categories).find(c=>c.active&&c.destination==='stores');
  assert.ok(category);
  const submitted=await merchant.context.request.put(endpoint,{headers,data:{name,city:'مدينة تجريبية',address:'شارع تجريبي',
   categoryId:category.id,stage:'submitted',revision:draft.revision,latitude:15.3694,longitude:44.191,publishLocation:true}});
  assert.equal(submitted.status(),200);
  const publicUrl=merchant.origin+'/public/stores/'+id;
  assert.equal((await merchant.context.request.get(publicUrl)).status(),404);
  const page=await operator.context.newPage();await page.goto(operator.origin);
  await page.getByRole('button',{name:'إدارة المتاجر',exact:false}).click({timeout:60000});
  await page.getByRole('button',{name:'اعتماد المتاجر',exact:false}).click();
  const row=page.getByRole('row').filter({hasText:name});
  await row.getByText('مسموح بنشرها عند الاعتماد').waitFor({timeout:30000});
  assert.ok((await row.textContent()).includes('15.3694'));
  await page.addScriptTag({path:axe});
  assert.deepEqual(await page.evaluate(async()=> (await window.axe.run(document.querySelector('table'),{
   runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
  let lost=false;
  await operator.context.route('**/operator/store-submissions/*/decision',async route=>{
   if(lost)return route.continue();
   lost=true;const response=await route.fetch();assert.equal(response.status(),200);return route.abort('failed');
  });
  await row.getByRole('button',{name:'اعتماد ونشر'}).click();
  await page.getByText('تم التحقق من نشر المتجر رقم '+id+'.').waitFor({timeout:30000});
  const response=await merchant.context.request.get(publicUrl);assert.equal(response.status(),200);
  assert.deepEqual((await response.json()).discoveryLocation,{latitude:15.3694,longitude:44.191});
  console.log('PASS private draft, operator consent review, lost approval response, public location and axe');
 }finally{await browser.close();}
})().catch(error=>{console.error(error);process.exitCode=1});
