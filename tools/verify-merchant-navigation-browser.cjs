// Run against the local synthetic Merchant web app with BTHWANI_SYNTHETIC_STATE and BTHWANI_AXE_PATH.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH;
 if(!state||!axe)throw Error('Provide synthetic state and axe path');
 const origin='http://merchant.localhost:'+(process.env.BTHWANI_PORT||'60279');
 const [identifier,password]=fs.readFileSync(path.join(state,'merchant.txt'),'utf8').trim().split('\n');
 const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(login.ok()||login.status()===303);
 const page=await context.newPage();await page.goto(origin);
 const pin=page.getByRole('button',{name:'تثبيت الطلبات',exact:true});
 await pin.waitFor({timeout:60000});
 assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
 await pin.focus();await page.keyboard.press('Enter');
 const unpin=page.getByRole('button',{name:'إلغاء تثبيت الطلبات',exact:true});
 await unpin.waitFor();assert.equal(await unpin.getAttribute('aria-pressed'),'true');assert.equal(await unpin.evaluate(n=>n===document.activeElement),true);
 await page.getByRole('button',{name:'طي الشريط الجانبي'}).click();
 await page.getByRole('button',{name:'توسيع الشريط الجانبي'}).waitFor();
 const order=page.getByRole('button',{name:/^الطلبات/});await order.focus();
 await order.getByText('الطلبات',{exact:true}).waitFor();
 await page.reload();await page.getByRole('button',{name:'توسيع الشريط الجانبي'}).waitFor({timeout:60000});
 await page.getByRole('button',{name:'توسيع الشريط الجانبي'}).click();
 await unpin.waitFor();await page.addScriptTag({path:axe});
 const violations=await page.evaluate(async()=> (await window.axe.run(document.querySelector('[aria-label="إلغاء تثبيت الطلبات"]').parentElement.parentElement,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
 assert.deepEqual(violations,[]);
 await unpin.click();await pin.waitFor();
 console.log('PASS RTL, keyboard pin, collapse, reload, expand, unpin and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
