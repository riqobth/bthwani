// Run against a synthetic Merchant preview. Input is [url, email, password].
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function verify(){
 const [url,email,password]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/(?:127\.0\.0\.1|merchant\.localhost):[0-9]+$/);
 const browser=await launchBrowser();
 let context,resource,digest;
 try{
  context=await browser.newContext({viewport:{width:1100,height:850}});
  const page=await context.newPage();
  await page.goto(url);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByText('المنتجات والمخزون',{exact:true}).first().click();
  const response=page.waitForResponse(r=>r.request().method()==='GET'&&/\/stores\/\d+\/catalogue\/items\/\d+\/image$/.test(new URL(r.url()).pathname));
  await page.getByRole('button',{name:/تحرير العرض —/}).first().click();
  const initial=await response;
  assert.equal(initial.status(),200);
  const before=await initial.json();
  assert.equal(before.digest,'','Use a synthetic item without an existing image');
  resource=initial.url();
  const png=await page.evaluate(()=>{
   const canvas=document.createElement('canvas');canvas.width=320;canvas.height=240;
   const ctx=canvas.getContext('2d');ctx.fillStyle='#246842';ctx.fillRect(0,0,320,240);
   return canvas.toDataURL('image/png').split(',')[1];
  });
  const chooserPromise=page.waitForEvent('filechooser');
  await page.getByRole('button',{name:'اختيار صورة المنتج',exact:true}).click();
  const chooser=await chooserPromise;
  await chooser.setFiles({name:'synthetic.png',mimeType:'image/png',buffer:Buffer.from(png,'base64')});
  await page.getByRole('button',{name:'أؤكد حق استخدام الصورة للمتجر',exact:true}).click();
  await page.getByLabel('مرجع حق الاستخدام').fill('Synthetic browser fixture');
  const put=page.waitForResponse(r=>r.url()===resource&&r.request().method()==='PUT');
  await page.getByRole('button',{name:'حفظ صورة المنتج',exact:true}).click();
  const saved=await put;assert.equal(saved.status(),200);
  digest=(await saved.json()).digest;
  assert.match(digest,/^[0-9a-f]{64}$/);
  await page.getByText('حُفظت صورة المنتج.',{exact:true}).waitFor();
  const ids=new URL(resource).pathname.match(/\/stores\/(\d+)\/catalogue\/items\/(\d+)\/image$/);
  assert.ok(ids);
  const publicUrl=url+'/public/stores/'+ids[1]+'/items/'+ids[2]+'/images/'+digest;
  const publicImage=await context.request.get(publicUrl);
  assert.equal(publicImage.status(),200);
  assert.match(publicImage.headers()['content-type'],/^image\/jpeg/);
  assert.deepEqual((await publicImage.body()).subarray(0,3),Buffer.from([255,216,255]));
  const remove=page.waitForResponse(r=>r.url()===resource&&r.request().method()==='PUT');
  await page.getByRole('button',{name:'إزالة الصورة',exact:true}).click();
  const cleared=await remove;assert.equal(cleared.status(),200);
  assert.equal((await cleared.json()).digest,'');
  digest=undefined;
  assert.equal((await context.request.get(publicUrl)).status(),404);
  await page.getByText('أزيلت صورة المنتج.',{exact:true}).waitFor();
  console.log('PASS synthetic catalog image select, save and remove');
 }finally{
  // Restore only the exact image written by this test if the UI failed.
  if(context&&resource&&digest){
   const restored=await context.request.put(resource,{headers:{Origin:url},data:{expected:digest,base64:'',rightsReference:'',rightsConfirmed:false}});
   assert.equal(restored.status(),200,'Synthetic image cleanup failed');
  }
  await browser.close();
 }
}
verify().catch(e=>{console.error(e.message);process.exitCode=1});
