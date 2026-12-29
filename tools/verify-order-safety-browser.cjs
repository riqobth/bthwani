// Local synthetic scenario only. Run after starting --order-safety-demo on a fresh profile.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE;
const order=Number(process.env.ORDER_ID);
const port=process.env.BTHWANI_PORT||'60279';
if(!state||!Number.isSafeInteger(order)||order<1||!/^[0-9]+$/.test(port))throw new Error('Provide synthetic state, order ID and local port');
async function login(ctx,role,origin){
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await ctx.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}});
 if(!flow.ok())throw new Error('Local login flow unavailable');
 const data=await flow.json(),csrf_token=data.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const r=await ctx.request.post(origin+'/self-service/login?flow='+encodeURIComponent(data.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 if(!r.ok()&&r.status()!==303)throw new Error('Local login failed');
}
const co='http://customer.localhost:'+port,mo='http://merchant.localhost:'+port,oo='http://operator.localhost:'+port;
const axe=process.env.BTHWANI_AXE_PATH;
if(!axe)throw new Error('Provide BTHWANI_AXE_PATH');
async function audit(p){await p.addScriptTag({path:axe});
 const violations=await p.evaluate(async()=>(await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
 assert.deepEqual(violations,[]);return violations;
}
(async()=>{const b=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});let c,m,o,stage='startup';try{
 const page=async(role,origin)=>{const ctx=await b.newContext({locale:'ar',viewport:{width:1440,height:1000}});await login(ctx,role,origin);const p=await ctx.newPage();p.setDefaultTimeout(45000);return [ctx,p]};
 const [cc,cp]=await page('customer',co);c=cp;stage='customer held';await c.goto(co+'/?order='+order);
 await c.getByText(/أُوقف تنفيذ الطلب مؤقتًا لمراجعة السلامة/).first().waitFor();
 assert.equal(await c.getByText('مراجعة سلامة تجريبية').count(),0);
 console.log('PASS customer hold',JSON.stringify({dir:await c.locator('html').getAttribute('dir'),axe:await audit(c)}));
 const [mc,mp]=await page('merchant',mo);m=mp;stage='merchant held';await m.goto(mo+'/?section=orders');
 await m.getByLabel('رقم الطلب',{exact:true}).first().fill(String(order));await m.getByRole('button',{name:'البحث برقم الطلب'}).click();
 await m.getByText(/أُوقف تنفيذ الطلب مؤقتًا لمراجعة السلامة/).first().waitFor();
 assert.equal(await m.getByRole('button',{name:'قبول الطلب',exact:true}).count(),0);
 console.log('PASS merchant hold',JSON.stringify({dir:await m.locator('html').getAttribute('dir'),axe:await audit(m)}));
 const [oc,op]=await page('operator',oo);o=op;stage='support queue';await o.goto(oo+'/#/support');
 await o.getByText('إحالات سلامة الطلبات').waitFor();
 await o.getByRole('button',{name:new RegExp('إحالة #.*طلب #'+order+'(?: |$)')}).click();
 await o.getByLabel('نتيجة مراجعة السلامة').fill('تمت مراجعة الحالة التجريبية');
 const calls=[];await oc.route(/\/operator\/order-safety\/\d+\/resolve$/,async r=>{
  const res=await r.fetch();assert.equal(res.status(),200);calls.push(r.request().postDataJSON());
  return calls.length===1?r.fulfill({status:503,contentType:'application/json',body:'{}'}):r.fulfill({response:res});
 });
 await o.getByRole('button',{name:'تسجيل نتيجة المراجعة'}).click();
 await o.getByRole('button',{name:'التحقق من الحل المحفوظ'}).waitFor();
 stage='recover resolution';await o.reload();await o.getByRole('button',{name:/استرداد حل الإحالة/}).click();
 await o.getByRole('button',{name:'التحقق من الحل المحفوظ'}).click();
 await o.getByText(/الحل · تمت مراجعة الحالة التجريبية/).waitFor();
 assert.equal(calls.length,2);assert.deepEqual(calls[0],calls[1]);
 console.log('PASS support lost-response replay',JSON.stringify({dir:await o.locator('html').getAttribute('dir'),axe:await audit(o)}));
 stage='release';await o.getByRole('button',{name:'عرض الطلب',exact:true}).click();
 await o.getByText('التنفيذ موقوف للسلامة').waitFor();
 await o.getByLabel('سبب تغيير السلامة').fill('تم السماح بالاستئناف');
 await o.getByRole('button',{name:'مراجعة الاستئناف'}).click();
 await o.getByRole('button',{name:'تأكيد',exact:true}).click();
 await o.getByText('لا يوجد إيقاف سلامة').waitFor();
 console.log('PASS operator release',JSON.stringify({dir:await o.locator('html').getAttribute('dir'),axe:await audit(o)}));
 await m.reload();await m.getByLabel('رقم الطلب',{exact:true}).first().fill(String(order));await m.getByRole('button',{name:'البحث برقم الطلب'}).click();
 await m.getByRole('button',{name:'قبول الطلب',exact:true}).waitFor();console.log('PASS merchant restored');
 }catch(e){console.error('FAIL',stage,e.message);process.exitCode=1}
 finally{await b.close()}
})()
