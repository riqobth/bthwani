// Run with a completed, unrated synthetic order in the local development profile.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,axe=process.env.BTHWANI_AXE_PATH,id=Number(process.env.ORDER_ID),port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!Number.isSafeInteger(id)||id<1||!/^\d+$/.test(port))throw Error('Provide synthetic state, order ID and axe path');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin='http://'+role+'.localhost:'+port;
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await(await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const r=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(r.ok()||r.status()===303);return {context,origin};
}
async function audit(page,locator){
 await page.addScriptTag({path:axe});
 const violations=await locator.evaluate(async el=>(await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
 assert.deepEqual(violations,[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const c=await login(browser,'customer'),o=await login(browser,'operator');
  const page=await c.context.newPage();await page.goto(c.origin+'/?order='+id);
  await page.getByTestId('order-store-rating').getByRole('button',{name:'4 من 5',exact:true}).click({timeout:60000});
  await page.getByRole('button',{name:'مراجعة التقييم'}).click();
  await page.getByRole('button',{name:'تأكيد التقييم'}).click();
  const body='مراجعة بصورة تجريبية '+id;
  await page.getByLabel('نص المراجعة').fill(body);
  await page.getByRole('button',{name:'مراجعة النص قبل الإرسال'}).click();
  await page.getByRole('button',{name:'تأكيد إرسال المراجعة'}).click();
  const panel=page.getByTestId('review-photo-editor');
  await panel.getByRole('button',{name:'اختيار صورة',exact:true}).waitFor({timeout:60000});
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');await audit(page,panel);
  const sample=await c.context.newPage();await sample.setContent('<html><body style="margin:0;background:#387b65;width:100px;height:100px"></body></html>');
  const image=await sample.screenshot({clip:{x:0,y:0,width:100,height:100}});await sample.close();
  const chooser=page.waitForEvent('filechooser');await panel.getByRole('button',{name:'اختيار صورة',exact:true}).click();
  await (await chooser).setFiles({name:'synthetic.png',mimeType:'image/png',buffer:image});
  await panel.getByRole('button',{name:'إرسال الصورة للمراجعة'}).waitFor();
  let count=0,command;
  await c.context.route('**/me/order-review-photos/'+id,async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   count++;
   if(count===1){command=route.request().postDataJSON();const r=await route.fetch();assert.equal(r.status(),200);return route.abort('failed')}
   if(count===2)assert.deepEqual(route.request().postDataJSON(),command);
   return route.continue();
  });
  await panel.getByRole('button',{name:'إرسال الصورة للمراجعة'}).click();
  await panel.getByRole('button',{name:'إعادة محاولة الإجراء نفسه'}).click();
  await panel.getByText('الصورة بانتظار مراجعة المشغل.').waitFor();assert.equal(count,2);
  await panel.getByRole('button',{name:'عرض الصورة المرسلة'}).click();
  await panel.getByAltText('معاينة صورة المراجعة').waitFor();
  const op=await o.context.newPage();await op.goto(o.origin+'/#/content-reviews');
  const review=op.locator('.ant-card').filter({hasText:body}).last();await review.waitFor({timeout:60000});
  await review.getByLabel('سبب القرار الداخلي').fill('نص تجريبي مقبول');
  await review.getByRole('button',{name:'نشر المراجعة'}).click();
  await op.getByRole('button',{name:'صور مراجعات المتاجر'}).click();
  const photo=op.locator('.ant-card').filter({hasText:body}).last();await photo.waitFor({timeout:60000});
  await photo.getByRole('button',{name:'عرض الصورة للمراجعة'}).click();
  await photo.getByAltText('صورة المراجعة المعلقة').waitFor();
  await audit(op,photo);
  await photo.getByLabel('سبب القرار الداخلي').fill('صورة تجريبية مقبولة');
  await photo.getByRole('button',{name:'نشر الصورة'}).click();await photo.waitFor({state:'hidden'});
  await page.reload();await panel.getByText('توجد صورة منشورة.').waitFor({timeout:60000});
  const read=await c.context.request.get(c.origin+'/me/order-review-photos/'+id);assert.equal(read.status(),200);
  const meta=await read.json();
  const publicImage=await c.context.request.get(c.origin+'/public/store-review-photos/'+meta.reviewId);
  assert.equal(publicImage.status(),200);assert.equal(publicImage.headers()['cache-control'],'no-store');
  assert.equal(publicImage.headers()['x-content-type-options'],'nosniff');
  await panel.getByRole('button',{name:'إزالة الصورة المنشورة'}).click();
  await panel.getByRole('button',{name:'تأكيد إزالة الصورة المنشورة'}).click();
  await panel.getByText('يمكنك إرفاق صورة للمراجعة قبل نشرها.').waitFor();
  assert.equal((await c.context.request.get(c.origin+'/public/store-review-photos/'+meta.reviewId)).status(),404);
  console.log('PASS Customer selection, lost response replay, Operator review, publication, removal, RTL and scoped axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
