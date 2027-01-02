// Local checkout interaction check. Readiness is simulated and no order is submitted.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,port=process.env.BTHWANI_PORT||'60279';
if(!state||!/^\d+$/.test(port))throw Error('Provide synthetic state and local port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:390,height:844}});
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
  const calls=[];let requestId;
  await page.route('**/*',async route=>{
   const request=route.request(),url=new URL(request.url()),method=request.method(),p=url.pathname;
   if(p.endsWith('/checkout-payment-readiness')){
    const response=await route.fetch(),body=await response.json();
    return route.fulfill({response,json:{...body,state:'wallet'}});
   }
   if(method==='PUT'&&p.endsWith('/orders/checkout-attempt')){
    const body=request.postDataJSON();requestId=body.requestId;calls.push('save');
    return route.fulfill({status:200,json:body});
   }
   if(method==='POST'&&p.endsWith('/orders')){
    calls.push('order');return route.fulfill({status:409,json:{error:'conflict'}});
   }
   if(method==='POST'&&p.endsWith('/checkout-attempt/'+requestId+'/close')){
    calls.push('close');return route.fulfill({status:200,json:{requestId}});
   }
   if(method==='GET'&&p.endsWith('/orders/requests/'+requestId)){
    calls.push('receipt');return route.fulfill(process.env.BTHWANI_RECEIPT_UNAVAILABLE
     ?{status:503,json:{error:'unavailable'}}:{status:404,json:{error:'not found'}});
   }
   if(method==='POST'&&p.endsWith('/discount-quote'))return route.continue();
   if(method!=='GET'&&method!=='HEAD')return route.abort();
   return route.continue();
  });
  await page.goto(origin+'/store/'+store.id);
  await page.getByRole('button',{name:/^إضافة (خبز بر · رغيف|عسل تجريبي · عبوة)$/}).first().click({timeout:60000});
  await page.getByRole('button',{name:/عرض الفاتورة/}).click({timeout:15000});
  await page.getByTestId('checkout-handover-choice').getByRole('button',{name:'الاستلام من المتجر',exact:true}).click();
  await page.getByTestId('checkout-payment-section').waitFor();
  const confirm=page.getByRole('button',{name:/^تأكيد الطلب/});
  await confirm.click({timeout:30000});
  await page.getByText(process.env.BTHWANI_RECEIPT_UNAVAILABLE
   ?/أُنهِيت المحاولة وتعذّر التحقق من الطلب/:/لم يُسجّل الطلب. احتفظنا بسلتك/).waitFor({timeout:30000});
  assert.deepEqual(calls,['save','order','close','receipt']);
  console.log('PASS checkout conflict closes and reads the original attempt before showing recovery');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.stack);process.exitCode=1});
