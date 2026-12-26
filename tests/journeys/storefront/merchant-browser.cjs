// Synthetic storefront-ui only. Input: [merchant origin, email, password, session token, store ID].
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');

async function run(){
 const [origin,email,password,token,storeId]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(origin,/^http:\/\/merchant\.localhost:\d+$/);
 assert.ok(Number.isSafeInteger(storeId)&&storeId>0);
 const browser=await launchBrowser();
 let context,resource,before,written;
 try{
  context=await browser.newContext({viewport:{width:1100,height:850}});
  const page=await context.newPage();
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await page.getByText('المنتجات والمخزون',{exact:true}).first().click();
  const read=page.waitForResponse(r=>r.request().method()==='GET'&&
   new RegExp(`/stores/${storeId}/catalogue/items/\\d+/image$`).test(new URL(r.url()).pathname));
  await page.getByRole('button',{name:/تحرير العرض —/}).first().click();
  const initial=await read;assert.equal(initial.status(),200);
  before=await initial.json();assert.match(before.digest,/^[0-9a-f]{64}$/);resource=initial.url();
  const png=await page.evaluate(()=>{
   const canvas=document.createElement('canvas');canvas.width=320;canvas.height=240;
   const ctx=canvas.getContext('2d');ctx.fillStyle='#246842';ctx.fillRect(0,0,320,240);
   return canvas.toDataURL('image/png').split(',')[1];
  });
  const chooser=page.waitForEvent('filechooser');
  await page.getByRole('button',{name:'اختيار صورة المنتج',exact:true}).click();
  await (await chooser).setFiles({name:'synthetic.png',mimeType:'image/png',buffer:Buffer.from(png,'base64')});
  await page.getByRole('button',{name:'أؤكد حق استخدام الصورة للمتجر',exact:true}).click();
  await page.getByLabel('مرجع حق الاستخدام').fill('Synthetic storefront browser fixture');
  const put=page.waitForResponse(r=>r.url()===resource&&r.request().method()==='PUT');
  await page.getByRole('button',{name:'حفظ صورة المنتج',exact:true}).click();
  const saved=await put;assert.equal(saved.status(),200);written=(await saved.json()).digest;
  assert.match(written,/^[0-9a-f]{64}$/);
  await page.getByText('حُفظت صورة المنتج.',{exact:true}).waitFor();
  const itemId=new URL(resource).pathname.match(/\/items\/(\d+)\/image$/)[1];
  const publicImage=await context.request.get(`${origin}/public/stores/${storeId}/items/${itemId}/images/${written}`);
  assert.equal(publicImage.status(),200);
  assert.match(publicImage.headers()['content-type'],/^image\/jpeg/);
  assert.deepEqual((await publicImage.body()).subarray(0,3),Buffer.from([255,216,255]));
  console.log('PASS synthetic Merchant image upload and public Customer readback');
 }finally{
  try{
   if(context&&resource&&before&&written){
    const pathname=new URL(resource).pathname;
    assert.match(pathname,new RegExp(`/stores/${storeId}/catalogue/items/\\d+/image$`));
    const restore=await fetch('http://127.0.0.1:60282'+pathname,{method:'PUT',
     headers:{'Content-Type':'application/json','X-Session-Token':token},body:JSON.stringify({
      expected:written,base64:before.base64,rightsReference:'AI generated BTHWANI synthetic demo',rightsConfirmed:true})});
    assert.equal(restore.status,200,'Synthetic image restoration failed');
   }
  }finally{await browser.close()}
 }
}
run().catch(error=>{console.error(error.message);process.exitCode=1});
