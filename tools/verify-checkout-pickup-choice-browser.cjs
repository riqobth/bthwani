// Local checkout interaction check. Readiness is simulated and no order is submitted.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,port=process.env.BTHWANI_PORT||'60279';
if(!state||!/^\d+$/.test(port))throw Error('Provide synthetic state and local port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const width=Number(process.env.BTHWANI_VIEWPORT_WIDTH||390);
  const context=await browser.newContext({locale:'ar',viewport:{width,height:844}});
  const origin='http://customer.localhost:'+port;
  const [identifier,password]=fs.readFileSync(path.join(state,'customer.txt'),'utf8').trim().split('\n');
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
   headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const stores=await context.request.get(origin+'/public/stores');
  const store=(await stores.json()).find(s=>s.name==='مخبز التجربة');assert.ok(store);
  const page=await context.newPage();
  await page.route('**/public/stores/*/checkout-payment-readiness*',async route=>{
   const response=await route.fetch(),body=await response.json();
   await route.fulfill({response,json:{...body,state:'pickup_choice'}});
  });
  await page.goto(origin+'/store/'+store.id);
  await page.getByRole('button',{name:/^إضافة (خبز بر · رغيف|عسل تجريبي · عبوة)$/}).first().click({timeout:60000});
  await page.getByRole('button',{name:/عرض الفاتورة/}).click({timeout:15000});
  await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  const handover=page.getByTestId('checkout-handover-choice');
  await handover.getByRole('button',{name:'كابتن بثواني',exact:true}).click();
  const onWay=page.getByRole('button',{name:'على طريقي · طلب إضافي اختياري'});
  await onWay.click();
  await page.getByLabel('ما الذي ترغب بإبلاغ الكابتن به؟').fill('يرجى الاتصال عند الوصول');
  await handover.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  assert.equal(await page.getByLabel('ما الذي ترغب بإبلاغ الكابتن به؟').count(),0);
  await handover.getByRole('button',{name:'كابتن بثواني',exact:true}).click();
  await page.getByLabel('ما الذي ترغب بإبلاغ الكابتن به؟').waitFor();
  assert.equal(await page.getByLabel('ما الذي ترغب بإبلاغ الكابتن به؟').inputValue(),'يرجى الاتصال عند الوصول');
  await handover.getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  const discounts=page.getByRole('button',{name:'خيارات الخصم والقسائم'});
  await discounts.click();
  await page.getByRole('button',{name:'لديك رمز كوبون؟'}).waitFor();
  await page.getByRole('button',{name:'إخفاء خيارات الخصم'}).click();
  const invoice=page.getByRole('button',{name:'تفاصيل الفاتورة'});
  await invoice.click();
  await page.getByTestId('checkout-price-summary').waitFor();
  await page.getByRole('button',{name:'إخفاء تفاصيل الفاتورة'}).click();
  assert.equal(await page.getByTestId('checkout-price-summary').count(),0);
  const choices=page.getByTestId('checkout-payment-options');
  const wallet=choices.getByRole('radio',{name:'المحفظة',exact:true});
  const cash=choices.getByRole('radio',{name:'الدفع نقدًا عند الاستلام',exact:true});
  const mixed=choices.getByRole('radio',{name:'المحفظة والنقد',exact:true});
  await wallet.waitFor();
  if(width>=320){
   const boxes=await Promise.all([wallet,cash,mixed].map(element=>element.boundingBox()));
   assert.ok(boxes.every(box=>box&&Math.abs(box.y-boxes[0].y)<2),'Payment choices should share a row');
  }
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  await wallet.click();assert.equal(await wallet.getAttribute('aria-checked'),'true');
  await cash.click();assert.equal(await cash.getAttribute('aria-checked'),'true');
  await page.getByText('ادفع المبلغ للمتجر عند استلام الطلب.').waitFor();
  await mixed.click();assert.equal(await mixed.getAttribute('aria-checked'),'true');
  await page.getByLabel('المبلغ من المحفظة').fill('1');
  await page.getByText(/للمتجر عند الاستلام/).waitFor();
  await page.getByRole('button',{name:'اعتماد تقسيم الدفع'}).click();
  if(process.env.BTHWANI_AXE_PATH){
   await page.addScriptTag({path:process.env.BTHWANI_AXE_PATH});
   const errors=await page.getByTestId('checkout-payment-section').evaluate(async el=>
    (await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
   assert.deepEqual(errors,[]);
  }
  console.log('PASS pickup wallet, cash, mixed selection, store disclosure and RTL');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
