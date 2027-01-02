// Local synthetic market only. Exercises all three payment choices on the same Store.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {screenshotPath}=require('./browser-artifacts.cjs');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,port=process.env.BTHWANI_PORT||'60279';
const axe=process.env.BTHWANI_AXE_PATH;
if(!state||!axe||!/^\d+$/.test(port))throw Error('Provide local synthetic state, axe path and port');
async function login(browser,role,host){
 const context=await browser.newContext({locale:'ar',viewport:{width:390,height:844}});
 const origin='http://'+host+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const result=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(result.ok()||result.status()===303);
 return {context,origin};
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const customer=await login(browser,'customer','customer');
  const merchant=await login(browser,'merchant','merchant');
  const stores=await merchant.context.request.get(merchant.origin+'/stores');
  const scope=stores.headers()['x-merchant-context'];
  const shop=(await stores.json()).find(s=>s.name==='سوق الحي التجريبي');
  assert.ok(shop&&scope);
  const merchantHeaders={'X-Merchant-Context':scope,Origin:merchant.origin,Referer:merchant.origin+'/'};
  const items=await (await merchant.context.request.get(merchant.origin+'/stores/'+shop.id+'/items',{headers:merchantHeaders})).json();
  const milk=items.find(i=>i.title==='حليب · عبوة');
  assert.ok(milk,'Synthetic milk fixture missing');
  const stock=await (await merchant.context.request.get(merchant.origin+'/stores/'+shop.id+'/items/'+milk.id+'/stock/locations',{headers:merchantHeaders})).json();
  if(stock.availableQty<3){
   const requestId=require('node:crypto').randomUUID();
   const receipt=await merchant.context.request.post(merchant.origin+'/stores/'+shop.id+'/items/'+milk.id+'/stock/receipts',{
    headers:merchantHeaders,data:{requestId,stockId:stock.stockId,quantity:20,reference:'Synthetic checkout '+requestId}});
   assert.ok(receipt.ok(),'Synthetic stock receipt failed '+receipt.status());
  }
  const readiness=await customer.context.request.get(customer.origin+'/public/stores/'+shop.id+'/checkout-payment-readiness?currency=YER');
  assert.equal((await readiness.json()).state,'choice');
  const page=await customer.context.newPage();
  try{
   for(const mode of ['wallet','cash','mixed']){
    await page.goto(customer.origin+'/store/'+shop.id);
    await page.getByRole('button',{name:/^إضافة حليب · عبوة$/}).first().click({timeout:30000});
    const invoice=page.getByRole('button',{name:/عرض الفاتورة/});
    const options=page.getByTestId('checkout-payment-options');
    await options.or(invoice).first().waitFor({timeout:30000});
    if(!await options.isVisible())await invoice.click();
    await options.waitFor();
    assert.equal(await options.getByRole('radio',{checked:true}).count(),0,'Customer must choose a payment method');
    await page.getByText('اختر طريقة الدفع المناسبة لك.').waitFor();
    if(mode==='wallet'){
     await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
     await page.getByText(/عند الاستلام الشخصي، المحفظة هي الطريقة المتاحة حاليًا/).waitFor();
     assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
     const boxes=await options.getByRole('radio').evaluateAll(elements=>elements.map(el=>{
      const r=el.getBoundingClientRect();return {width:r.width,height:r.height,top:r.top};
     }));
     assert.equal(boxes.length,3);
     assert.ok(boxes.every(b=>b.width>=70&&b.height<=80),'Payment choices must remain readable on pickup');
     assert.ok(Math.max(...boxes.map(b=>b.top))-Math.min(...boxes.map(b=>b.top))<=2,'Payment choices must share a row');

     await page.addScriptTag({path:axe});
     const errors=await page.getByTestId('checkout-payment-section').evaluate(async el=>
      (await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa','wcag22aa']}})).violations.map(v=>v.id));
     assert.deepEqual(errors,[]);
     if(process.env.BTHWANI_CHECKOUT_SCREENSHOT)await page.screenshot({path:process.env.BTHWANI_CHECKOUT_SCREENSHOT});
     if(process.env.BTHWANI_CHECKOUT_PAYMENT_SCREENSHOT){
      await options.scrollIntoViewIfNeeded();
      await page.screenshot({path:process.env.BTHWANI_CHECKOUT_PAYMENT_SCREENSHOT});
     }
    }
    if(mode==='wallet')await page.getByRole('button',{name:'اختيار التوصيل بكابتن بثواني',exact:true}).click();
    else await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'كابتن بثواني'}).click();
    await page.getByRole('button',{name:'تعديل العنوان',exact:true}).click();
    await page.getByPlaceholder('اسم المستلم').fill('عميل تجريبي');
    await page.getByPlaceholder('عنوان التوصيل').fill('شارع تجريبي، مبنى ١');
    await options.getByRole('radio',{name:{wallet:'المحفظة',cash:'الدفع نقدًا عند الاستلام',mixed:'المحفظة والنقد'}[mode],exact:true}).click();
    assert.equal(await options.getByRole('radio',{checked:true}).count(),1);
    if(mode==='mixed'){
     const mixed=page.getByTestId('checkout-mixed-payment');
     await mixed.getByLabel('المبلغ من المحفظة').fill('1');
     await mixed.getByRole('button',{name:'اعتماد تقسيم الدفع'}).click();
    }
    if(mode!=='wallet'){
     const risk=page.getByRole('button',{name:'أؤكد تفاصيل الطلب النقدي'});
     await risk.or(page.getByRole('button',{name:/^تأكيد الطلب/})).first().waitFor();
     if(await risk.isVisible())await risk.click();
    }
    const submitted=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders',{timeout:60000});
    await page.getByRole('button',{name:/^تأكيد الطلب(?: وفق الشروط المعروضة)?$/}).click();
    const response=await submitted;
    assert.ok(response.ok(),mode+' order rejected '+response.status()+' '+await response.text()+
     ' mode='+JSON.stringify({paymentMode:response.request().postDataJSON().paymentMode,
      riskConfirmed:response.request().postDataJSON().riskConfirmed}));
    const order=await response.json();
    const body=response.request().postDataJSON();
    assert.equal(body.paymentMode,mode);
    const receipt=page.getByTestId('customer-order-receipt');
    await receipt.waitFor({timeout:30000});
    if(mode!=='cash'){
     await receipt.getByRole('button',{name:'الدفع بالمحفظة',exact:true}).click();
     const paid=page.waitForResponse(r=>r.request().method()==='POST'&&new URL(r.url()).pathname==='/orders/'+order.id+'/pay');
     await receipt.getByRole('button',{name:/^تأكيد حجز /}).click();
     assert.ok((await paid).ok());
    }
    const read=await customer.context.request.get(customer.origin+'/orders/'+order.id);
    assert.ok(read.ok());
    const actual=await read.json();
    if(mode==='mixed'){
     assert.equal(actual.paymentSplit.walletMinor,100);
     assert.equal(actual.paymentSplit.walletMinor+actual.paymentSplit.cashMinor,actual.totalMinor);
    }
    const merchantRead=await merchant.context.request.get(merchant.origin+'/stores/'+shop.id+'/orders/'+order.id,{headers:{'X-Merchant-Context':scope}});
    assert.equal(merchantRead.status(),200);
    const merchantOrder=await merchantRead.json();
    if(mode==='mixed')assert.deepEqual(merchantOrder.paymentSplit,actual.paymentSplit);
    const accepted=await merchant.context.request.post(merchant.origin+'/stores/'+shop.id+'/orders/'+order.id+'/transition',{
     headers:{'X-Merchant-Context':scope,Origin:merchant.origin,Referer:merchant.origin+'/'},
     data:{action:'accept',revision:merchantOrder.revision}
    });
    assert.ok(accepted.ok(),mode+' Merchant acceptance failed '+accepted.status());
    assert.equal((await accepted.json()).status,'accepted');
    console.log('PASS synthetic '+mode+' order '+order.id);
   }
  }catch(error){
   await page.screenshot({path:screenshotPath('checkout-payment-choice-failure.png')});
   throw error;
  }
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1});
