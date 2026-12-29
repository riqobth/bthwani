// Local synthetic scenario only. Start a fresh isolated profile with --custody-return-demo.
// Set BTHWANI_SYNTHETIC_STATE, ORDER_ID, BTHWANI_AXE_PATH and optionally BTHWANI_PORT.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE;
const order=Number(process.env.ORDER_ID);
const port=process.env.BTHWANI_PORT||'60279';
const axe=process.env.BTHWANI_AXE_PATH;
if(!state||!Number.isSafeInteger(order)||order<1||!/^\d+$/.test(port)||!axe)
 throw new Error('Provide synthetic state, order ID, local port and axe path');
const origin=role=>'http://'+role+'.localhost:'+port;
async function login(ctx,role){
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const base=origin(role);
 const flow=await ctx.request.get(base+'/self-service/login/browser',{headers:{Accept:'application/json'}});
 if(!flow.ok())throw new Error('Local login flow unavailable');
 const data=await flow.json(),csrf_token=data.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const r=await ctx.request.post(base+'/self-service/login?flow='+encodeURIComponent(data.id),{
  headers:{Accept:'application/json',Origin:base,Referer:base+'/'},
  data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 if(!r.ok()&&r.status()!==303)throw new Error('Local login failed for '+role);
}
async function audit(page){
 await page.addScriptTag({path:axe});
 const result=await page.evaluate(async()=>(await window.axe.run(document,{runOnly:{
  type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
 assert.deepEqual(result,[]);
 const dir=await page.locator('html').getAttribute('dir');
 assert.equal(dir,'rtl');
 return {dir,axe:result};
}
async function intercept(ctx,pattern){
 const calls=[];
 await ctx.route(pattern,async route=>{
  if(route.request().method()!=='POST')return route.continue();
  const body=route.request().postDataJSON();
  const response=await route.fetch();
  assert.equal(response.status(),200);
  calls.push(body);
  return calls.length===1?route.fulfill({status:503,contentType:'application/json',body:'{}'}):route.fulfill({response});
 });
 return calls;
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 let stage='startup';
 try{
  const page=async role=>{
   const ctx=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
   await login(ctx,role);const p=await ctx.newPage();p.setDefaultTimeout(45000);return [ctx,p];
  };
  const [cc,c]=await page('captain');
  const captainCalls=await intercept(cc,new RegExp('/captain/orders/'+order+'/safety/custody-return$'));
  stage='captain request';await c.goto(origin('captain')+'/');
  await c.getByText('إرجاع الحيازة إلى المتجر').waitFor();
  await c.getByRole('button',{name:'مراجعة طلب الإرجاع'}).click();
  const privateReason='سبب إرجاع تجريبي خاص '+order;
  await c.getByLabel('سبب الإرجاع').fill(privateReason);
  console.log('PASS captain review',JSON.stringify(await audit(c)));
  await c.getByRole('button',{name:'تأكيد طلب الإرجاع'}).click();
  await c.getByRole('button',{name:'التحقق من طلب الإرجاع المحفوظ'}).waitFor();
  stage='captain replay';await c.getByRole('button',{name:'التحقق من طلب الإرجاع المحفوظ'}).click();
  await c.getByText('طلب الإرجاع مسجّل. ينتظر تأكيد المتجر.').waitFor();
  assert.equal(captainCalls.length,2);assert.deepEqual(captainCalls[0],captainCalls[1]);
  await c.reload();await c.getByText('طلب الإرجاع مسجّل. ينتظر تأكيد المتجر.').waitFor();
  console.log('PASS captain lost-response replay and reload');
  const [mc,m]=await page('merchant');
  const merchantCalls=await intercept(mc,new RegExp('/stores/\\d+/orders/'+order+'/safety/custody-return$'));
  stage='merchant review';await m.goto(origin('merchant')+'/?section=orders');
  await m.getByLabel('رقم الطلب',{exact:true}).first().fill(String(order));
  await m.getByRole('button',{name:'البحث برقم الطلب'}).click();
  await m.getByRole('button',{name:'مراجعة إرجاع الحيازة للمتجر'}).click();
  await m.getByText('سبب الطلب · '+privateReason).waitFor();
  console.log('PASS merchant review',JSON.stringify(await audit(m)));
  await m.getByRole('button',{name:'أؤكد استلام الشحنة فعليًا'}).click();
  await m.getByRole('button',{name:'التحقق من التأكيد المحفوظ'}).waitFor();
  stage='merchant replay';await m.getByRole('button',{name:'التحقق من التأكيد المحفوظ'}).click();
  await m.getByText('تأكد استلام المتجر للشحنة المرتجعة.').waitFor();
  assert.equal(merchantCalls.length,2);assert.deepEqual(merchantCalls[0],merchantCalls[1]);
  await m.reload();
  await m.getByLabel('رقم الطلب',{exact:true}).first().fill(String(order));
  await m.getByRole('button',{name:'البحث برقم الطلب'}).click();
  await m.getByRole('button',{name:'مراجعة إرجاع الحيازة للمتجر'}).click();
  await m.getByText('تأكد استلام المتجر للشحنة المرتجعة.').waitFor();
  console.log('PASS merchant lost-response replay and reload');
  const [,customer]=await page('customer');
  stage='customer privacy';await customer.goto(origin('customer')+'/?order='+order);
  await customer.getByText(/أُوقف تنفيذ الطلب مؤقتًا لمراجعة السلامة/).first().waitFor();
  assert.equal(await customer.getByText(privateReason).count(),0);
  assert.equal(await customer.getByText('تأكيد استلام المتجر للشحنة المرتجعة').count(),0);
  console.log('PASS customer privacy and hold',JSON.stringify(await audit(customer)));
 }catch(error){console.error('FAIL',stage,error.message);process.exitCode=1}
 finally{await browser.close()}
})().catch(error=>{console.error(error.message);process.exitCode=1});
