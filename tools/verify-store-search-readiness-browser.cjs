// Run after ./dev live up merchant customer --store-search-demo.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH;
if(!state||!axe)throw Error('Provide synthetic state and axe path');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const port=process.env.BTHWANI_PORT||'60279',origin='http://merchant.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const stores=await (await context.request.get(origin+'/stores')).json(),id=stores.find(s=>s.name==='مخبز التجربة').id;
  const pages=await (await context.request.get(origin+'/stores/'+id+'/content/pages')).json();
  const about=pages.find(p=>p.kind==='about');assert.equal(about.status,'published');
  const publicStore=async()=>{const r=await context.request.get(origin+'/public/stores/'+id);assert.equal(r.status(),200);return r.json()};
  assert.equal((await publicStore()).searchMetadata.description,about.arabic);
  const customer=await context.newPage();
  await customer.goto('http://customer.localhost:'+port+'/store/'+id);
  await customer.waitForFunction(text=>document.querySelector('meta[name="description"]')?.getAttribute('content')===text,about.arabic,{timeout:60000});
  await customer.close();
  const page=await context.newPage();await page.goto(origin);
  const card=page.getByTestId('store-search-readiness');await card.getByText(about.arabic,{exact:true}).waitFor({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  assert.deepEqual(await card.evaluate(async node=>(await window.axe.run(node,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
  let failed=false;
  await context.route('**/content/stores/*/pages',route=>{
   if(!failed){failed=true;return route.fulfill({status:503,contentType:'application/json',body:'{}'})}
   return route.continue();
  });
  await page.reload();
  await card.getByText('تعذر التحقق من جاهزية الصفحة.').waitFor({timeout:60000});
  await card.getByRole('button',{name:'إعادة المحاولة'}).click();
  await card.getByText(about.arabic,{exact:true}).waitFor();
  await card.getByRole('button',{name:'تحرير صفحة نبذة عن المتجر'}).click();
  await page.getByRole('button',{name:'نشر الصفحة'}).waitFor({timeout:30000});
  console.log('PASS public metadata, Customer web metadata, bilingual checklist, recovery, repair navigation, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
