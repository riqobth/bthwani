// Verify published business links without opening an external service.
const assert=require('node:assert/strict');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const storeName=process.env.STORE_NAME||'متجر اختبار التواصل';
const store=Number(process.env.STORE_ID),port=process.env.BTHWANI_PORT||'60279',axe=process.env.BTHWANI_AXE_PATH;
if(!Number.isSafeInteger(store)||store<1||!/^\d+$/.test(port)||!axe)throw new Error('Provide synthetic STORE_ID, local port and axe path');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  await context.addInitScript(()=>{window.open=(url)=>{window.__openedLinks??=[];window.__openedLinks.push(String(url));return null}});
  const page=await context.newPage();
  const cdp=await context.newCDPSession(page);await cdp.send('Page.enable');
  const navigations=[];cdp.on('Page.frameRequestedNavigation',e=>navigations.push(e.url));
  cdp.on('Page.windowOpen',e=>navigations.push(e.url));
  const origin='http://customer.localhost:'+port;
  await page.goto(origin+'/?browse=1&search=1');
  await page.getByLabel('البحث في المتاجر').fill(storeName);
  const result=page.getByRole('button',{name:'فتح '+storeName});
  await result.waitFor({timeout:60000});
  await result.click();
  const phone=page.getByRole('button',{name:/اتصال بالمتجر/}),whatsapp=page.getByRole('button',{name:/واتساب المتجر/});
  await phone.waitFor({timeout:60000});await whatsapp.waitFor();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=>(await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  await phone.click();
  for(let attempt=0;attempt<50&&!navigations.some(x=>x.startsWith('tel:'));attempt++)await page.waitForTimeout(100);
  await whatsapp.click();
  await page.waitForFunction(()=>window.__openedLinks?.some(x=>x.startsWith('https:')),{},{timeout:10000});
  const links=[...navigations,...(await page.evaluate(()=>window.__openedLinks??[]))];
  assert.ok(links.some(x=>/^tel:\+[1-9]\d{7,14}$/.test(x)));
  assert.ok(links.some(x=>/^https:\/\/wa\.me\/[1-9]\d{7,14}$/.test(x)));
  await page.getByText('متجر للتواصل فقط').waitFor();
  assert.equal(new URL(page.url()).pathname,'/store/'+store);
  assert.equal(await page.getByRole('button',{name:/إضافة إلى السلة/}).count(),0);
  console.log('PASS anonymous contact-only Store, published links, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
