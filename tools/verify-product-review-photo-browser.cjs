// Run with a completed synthetic order whose product rating has no photo.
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
 assert.deepEqual(await locator.evaluate(async el=>(await window.axe.run(el,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id)),[]);
}
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const c=await login(browser,'customer'),o=await login(browser,'operator');
  const ratings=await(await c.context.request.get(c.origin+'/me/order-product-ratings/'+id)).json();
  const product=ratings.items[0];assert.ok(product);
  const page=await c.context.newPage();await page.goto(c.origin+'/?order='+id);
  const panel=page.getByTestId('product-rating-'+product.productId);
  if(!product.score){
   await panel.getByRole('button',{name:'تقييم المنتج'}).click({timeout:60000});
   await panel.getByRole('button',{name:'4 من 5',exact:true}).click();
   await panel.getByRole('button',{name:'حفظ تقييم المنتج'}).click();
  }
  await panel.getByRole('button',{name:'إدارة صورة التقييم'}).click({timeout:60000});
  const editor=panel.getByTestId('review-photo-editor');
  await editor.getByRole('button',{name:/اختيار صورة|سحب الصورة المعلقة|إزالة الصورة المنشورة/}).first().waitFor();
  if(await editor.getByRole('button',{name:'سحب الصورة المعلقة'}).isVisible()){
   await editor.getByRole('button',{name:'سحب الصورة المعلقة'}).click();
  }
  if(await editor.getByRole('button',{name:'إزالة الصورة المنشورة'}).isVisible()){
   await editor.getByRole('button',{name:'إزالة الصورة المنشورة'}).click();
   await editor.getByRole('button',{name:'تأكيد إزالة الصورة المنشورة'}).click();
  }
  await editor.getByRole('button',{name:'اختيار صورة',exact:true}).waitFor();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');await audit(page,editor);
  const sample=await c.context.newPage();await sample.setContent('<html><body style="margin:0;background:#387b65;width:100px;height:100px"></body></html>');
  const image=await sample.screenshot({clip:{x:0,y:0,width:100,height:100}});await sample.close();
  const chooser=page.waitForEvent('filechooser');await editor.getByRole('button',{name:'اختيار صورة',exact:true}).click();
  await (await chooser).setFiles({name:'synthetic.png',mimeType:'image/png',buffer:image});
  let count=0,command;
  await c.context.route('**/me/orders/'+id+'/products/'+product.productId+'/review-photo',async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   count++;
   if(count===1){command=route.request().postDataJSON();assert.equal(command.consent,true);
    const r=await route.fetch();assert.equal(r.status(),200);return route.abort('failed')}
   if(count===2)assert.deepEqual(route.request().postDataJSON(),command);
   return route.continue();
  });
  await editor.getByRole('button',{name:'الموافقة وإرسال الصورة للمراجعة'}).click();
  await editor.getByRole('button',{name:'إعادة محاولة الإجراء نفسه'}).click();
  await editor.getByText('الصورة بانتظار مراجعة المشغل.').waitFor();assert.equal(count,2);
  const meta=await(await c.context.request.get(c.origin+'/me/orders/'+id+'/products/'+product.productId+'/review-photo')).json();
  const op=await o.context.newPage();await op.goto(o.origin+'/#/content-reviews');
  await op.getByRole('button',{name:'صور تقييمات المنتجات'}).click({timeout:60000});
  const card=op.locator('.ant-card').filter({hasText:product.title.split(' · ')[0]}).last();await card.waitFor();
  await card.getByRole('button',{name:'عرض الصورة للمراجعة'}).click();
  await card.getByAltText('صورة المراجعة المعلقة').waitFor();await audit(op,card);
  await card.getByLabel('سبب القرار الداخلي').fill('صورة تجريبية مقبولة');
  await card.getByRole('button',{name:'نشر الصورة'}).click();await card.waitFor({state:'hidden'});
  await page.reload();await panel.getByRole('button',{name:'إدارة صورة التقييم'}).click({timeout:60000});
  await editor.getByText('توجد صورة منشورة.').waitFor();
  const orderResponse=await c.context.request.get(c.origin+'/orders/'+id);assert.ok(orderResponse.ok());
  const order=await orderResponse.json(),offer=order.items[0].itemId;
  const list=await c.context.request.get(c.origin+'/public/offers/'+offer+'/review-photos');assert.ok(list.ok());
  assert.ok((await list.json()).items.some(v=>v.reviewId===meta.reviewId));
  const pub=c.origin+'/public/offers/'+offer+'/review-photos/'+meta.reviewId;
  const img=await c.context.request.get(pub);assert.equal(img.status(),200);assert.equal(img.headers()['cache-control'],'no-store');
  const publicPage=await c.context.newPage();
  await publicPage.goto(c.origin+'/store/'+order.storeId+'?item='+offer);
  await publicPage.getByRole('button',{name:'عرض صور التقييمات'}).click({timeout:60000});
  const published=publicPage.getByTestId('product-review-photo-'+meta.reviewId);
  await published.getByRole('button',{name:'عرض صورة التقييم'}).click();
  await published.getByAltText('صورة تقييم المنتج').waitFor();
  assert.equal(await publicPage.locator('html').getAttribute('dir'),'rtl');await audit(publicPage,published);
  await publicPage.close();
  await op.getByRole('button',{name:'إزالة الصور المنشورة'}).click();
  const removal=op.locator('.ant-card').filter({hasText:product.title.split(' · ')[0]}).last();
  await removal.getByRole('button',{name:'عرض الصورة للمراجعة'}).click();
  await removal.getByAltText('صورة المراجعة المنشورة').waitFor();
  await removal.getByLabel('سبب القرار الداخلي').fill('إزالة تجريبية وفق السياسة');
  let removals=0,removalCommand;
  await o.context.route('**/operator/product-review-photos/'+meta.reviewId,async route=>{
   if(route.request().method()!=='PUT')return route.continue();
   removals++;
   if(removals===1){removalCommand=route.request().postDataJSON();const r=await route.fetch();assert.equal(r.status(),200);return route.abort('failed')}
   assert.deepEqual(route.request().postDataJSON(),removalCommand);return route.continue();
  });
  const preview=await o.context.request.get(o.origin+'/operator/product-review-photos/'+meta.reviewId+'/image/published?revision=999999');
  assert.equal(preview.status(),409);
  await removal.getByRole('button',{name:'إزالة الصورة المنشورة'}).click();
  await removal.getByRole('button',{name:'إعادة محاولة القرار'}).waitFor();
  assert.equal(await op.getByRole('button',{name:'تحديث المراجعات',exact:true}).isDisabled(),true);
  assert.equal(await op.getByRole('button',{name:'صور تقييمات المنتجات'}).isDisabled(),true);
  await removal.getByRole('button',{name:'إعادة محاولة القرار'}).click();await removal.waitFor({state:'hidden'});assert.equal(removals,2);
  await page.reload();await panel.getByRole('button',{name:'إدارة صورة التقييم'}).click({timeout:60000});
  await editor.getByText('يمكنك إرفاق صورة للمراجعة قبل نشرها.').waitFor();
  assert.equal((await c.context.request.get(pub)).status(),404);
  console.log('PASS product photo consent, lost response replay, moderation, publication, removal, RTL and scoped axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
