const { screenshotPath } = require('./browser-artifacts.cjs');
// Run against a disposable synthetic draft explicitly selected by the caller.
const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path');
const {chromium} = require(process.env.BTHWANI_PLAYWRIGHT_MODULE || path.join(process.cwd(), '.git/bthwani-browser-tools/node_modules/playwright-core'));
const state = process.env.BTHWANI_SYNTHETIC_STATE, axe = process.env.BTHWANI_AXE_PATH;
const id = Number(process.env.BTHWANI_SETUP_TEST_STORE_ID);
const name = process.env.BTHWANI_SETUP_TEST_STORE_NAME;
if (!state || !axe || !Number.isSafeInteger(id) || id < 1 || !name) throw Error('Provide synthetic state, axe, Store ID and exact synthetic Store name');
(async () => {
 const browser = await chromium.launch({channel:'chrome', args:['--no-sandbox','--no-proxy-server']});
 const context = await browser.newContext({locale:'ar', viewport:{width:1440,height:1000}});
 const origin = 'http://merchant.localhost:' + (process.env.BTHWANI_PORT || '60279');
 let original, headers;
 const endpoint = origin + '/stores/' + id + '/draft';
 const input = ({name,city,address,categoryId,stage,revision,latitude,longitude,publishLocation}) => ({name,city,address,categoryId,stage,revision,latitude,longitude,publishLocation});
 const read = async () => {
  const response = await context.request.get(endpoint,{headers});
  assert.equal(response.status(),200);
  return response.json();
 };
 try {
  const identity = process.env.BTHWANI_SETUP_TEST_IDENTITY || 'merchant';
  if (!['merchant','merchant-other'].includes(identity)) throw Error('Invalid synthetic Merchant identity');
  const [identifier,password] = fs.readFileSync(path.join(state,identity+'.txt'),'utf8').trim().split('\n');
  const flow = await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token = flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login = await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok() || login.status()===303);
  const stores = await context.request.get(origin+'/stores');
  const scope = stores.headers()['x-merchant-context'];
  assert.ok(scope);
  assert.ok((await stores.json()).some(s=>s.id===id && s.name===name));
  headers = {Origin:origin,Referer:origin+'/', 'X-Merchant-Context':scope};
  original = await read();
  assert.equal(original.name,name);
  assert.equal(original.stage,'draft');
  assert.equal(original.categoryId,null,'Use a fresh synthetic draft');
  assert.equal(original.city,''); assert.equal(original.address,'');
  const categories = await (await context.request.get(origin+'/discovery-categories')).json();
  const category = categories.items?.find(c=>c.active&&c.destination==='stores') ??
   (Array.isArray(categories) ? categories.find(c=>c.active&&c.destination==='stores') : null);
  assert.ok(category, 'An active Store category is required');
  const page = await context.newPage();
  const effort = {clicks:0, entries:0, navigation:0};
  const click = async locator => {await locator.click(); effort.clicks++;};
  const fill = async (locator,value) => {await locator.fill(value); effort.entries++;};
  page.on('console', message => { if (message.type()==='error') console.error('Browser:',message.text().slice(0,1400)); });
  await page.goto(origin);
  await page.getByRole('button',{name:'تغيير المتجر'}).click({timeout:60000});
  await page.getByRole('button',{name,exact:true}).click();
  await page.getByText(/الخطوة 2 من 4/).waitFor({timeout:60000});
  await click(page.getByRole('button',{name:'التسوق والتوصيل',exact:true}));
  await click(page.getByRole('button',{name:category.nameAr,exact:true}));
  const reservations = (categories.items||categories).find(c=>c.active&&c.destination==='reservations');
  if (reservations) {
   await page.getByRole('button',{name:'العروض والحجوزات',exact:true}).click();
   assert.equal(await page.getByRole('button',{name:category.nameAr,exact:true}).count(),0);
   await page.getByRole('button',{name:reservations.nameAr,exact:true}).click();
   await page.getByRole('button',{name:'التسوق والتوصيل',exact:true}).click();
   await page.getByRole('button',{name:category.nameAr,exact:true}).click();
  }
  let lost = false;
  await context.route('**/stores/'+id+'/draft',async route => {
   if (route.request().method()==='PUT' && !lost) {
    lost = true;
    const response = await route.fetch();
    assert.equal(response.status(),200);
    return route.abort('failed');
   }
   return route.continue();
  });
  await page.getByRole('button',{name:'حفظ ومتابعة'}).click();
  await page.getByText(/تعذر الاتصال بالخدمة/).first().waitFor({timeout:30000});
  assert.equal((await read()).categoryId,category.id);
  await click(page.getByRole('button',{name:'حفظ ومتابعة'}));
  await page.getByText(/الخطوة 3 من 4/).waitFor({timeout:30000});
  await fill(page.getByRole('textbox',{name:'المدينة'}),'مدينة تحقق');
  await fill(page.getByRole('textbox',{name:'العنوان'}),'شارع التحقق، مبنى ١');
  await page.getByRole('button',{name:'تحديد نقطة الموقع اختياريًا'}).click();
  await page.getByRole('button',{name:/إدخال موقع المتجر على الخريطة يدويًا/}).click();
  await page.getByRole('textbox',{name:'خط عرض المتجر'}).fill('15.3694');
  await page.getByRole('textbox',{name:'خط طول المتجر'}).fill('44.191');
  await click(page.getByRole('button',{name:'حفظ ومتابعة'}));
  await page.getByText(/الخطوة 4 من 4/).waitFor({timeout:30000});
  await page.addScriptTag({path:axe});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await page.screenshot({path:screenshotPath('bthwani-setup-review.png'),fullPage:true});
  const violations = await page.evaluate(async()=> (await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>({id:v.id,nodes:v.nodes.map(n=>({html:n.html.slice(0,350),target:n.target,context:document.querySelector(n.target[0])?.parentElement?.textContent?.slice(0,300)}))})));
  assert.deepEqual(violations,[]);
  await page.screenshot({path:screenshotPath('bthwani-setup-review.png'),fullPage:true});
  await page.getByRole('button',{name:'تحسينات المتجر الاختيارية'}).click();
  await page.getByRole('button',{name:'إدارة شعار المتجر'}).click();
  await page.getByRole('button',{name:'العودة لإعداد المتجر'}).filter({visible:true}).first().click();
  await page.getByRole('button',{name:'تحرير نبذة المتجر'}).click();
  await page.getByTestId('merchant-store-pages-editor').waitFor({timeout:30000});
  await page.getByRole('button',{name:'العودة لإعداد المتجر'}).filter({visible:true}).first().click();
  await page.getByRole('button',{name:'تعديل المدينة والعنوان'}).click();
  await page.getByRole('textbox',{name:'العنوان'}).waitFor();
  await page.getByRole('button',{name:'حفظ ومتابعة'}).click();
  await page.getByText(/الخطوة 4 من 4/).waitFor({timeout:30000});
  await page.reload();
  await page.getByRole('button',{name:'تغيير المتجر'}).click({timeout:60000});
  await page.getByRole('button',{name,exact:true}).click();
  await page.getByText(/الخطوة 4 من 4/).waitFor({timeout:30000});
  const consent = page.getByRole('switch',{name:'السماح بنشر نقطة الموقع للعامة'});
  assert.equal(await consent.isChecked(),false);
  await consent.click();
  await click(page.getByRole('button',{name:'إرسال للمراجعة'}));
  await page.getByRole('button',{name:'سحب طلب المراجعة'}).waitFor({timeout:30000});
  await page.getByText('النشاط الأساسي',{exact:true}).waitFor({timeout:30000});
  await page.getByText(category.nameAr,{exact:true}).first().waitFor({timeout:30000});
  const submitted = await read();
  assert.equal(submitted.stage,'submitted');
  assert.equal(submitted.latitude,15.3694); assert.equal(submitted.longitude,44.191);
  assert.equal(submitted.publishLocation,true);
  await page.getByRole('button',{name:'نظرة عامة',exact:true}).first().click();
  await page.getByRole('button',{name:'مراجعة طلب النشر',exact:true}).first().click();
  await page.getByRole('button',{name:'سحب طلب المراجعة'}).click();
  await page.getByText(/الخطوة 4 من 4/).waitFor({timeout:30000});
  assert.equal((await read()).publishLocation,false);
  assert.deepEqual(effort,{clicks:5,entries:2,navigation:0});
  console.log('Happy-path setup interactions',JSON.stringify(effort),'(excludes optional pin, consent, recovery and review edit checks)');
  console.log('PASS guided setup, lost response retry, durable resume, review, submit, withdraw, RTL and axe');
 } finally {
  try {
  if (original && headers) {
   const current = await read();
   if (current.stage==='draft') {
    const response = await context.request.put(endpoint,{headers,data:input({...original,revision:current.revision})});
    assert.equal(response.status(),200,'Restore synthetic draft');
   } else if (current.stage==='submitted') {
    const withdrawn = await context.request.put(endpoint,{headers,data:input({...current,stage:'draft',publishLocation:false})});
    assert.equal(withdrawn.status(),200);
    const draft = await withdrawn.json();
    const restored = await context.request.put(endpoint,{headers,data:input({...original,revision:draft.revision})});
    assert.equal(restored.status(),200);
   }
  }
  } finally { await browser.close(); }
 }
})().catch(e=>{console.error(e);process.exitCode=1});
