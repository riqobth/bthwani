// Verify the local Merchant overview pauses its reads while the tab is hidden.
const assert=require('node:assert/strict');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');

(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const {page,origin,context}=await login(browser,'merchant');
  const reads=[];
  page.on('request',request=>{
   const path=new URL(request.url()).pathname;
   if(request.method()==='GET'&&/^\/stores\/\d+\/(draft|availability|intake-readiness|items)$/.test(path))reads.push(path);
  });
  await page.goto(origin+'/');
  const overview=page.getByTestId('merchant-current-orders');
  await audit(page,overview);
  await page.waitForFunction(()=>document.body.innerText.includes('مساحة المتجر'));
  for(const part of ['draft','availability','intake-readiness','items']){
   assert.ok(reads.some(path=>path.endsWith('/'+part)), 'Missing initial '+part+' read');
  }
  await page.evaluate(()=>{
   Object.defineProperty(document,'visibilityState',{configurable:true,value:'hidden'});
   document.dispatchEvent(new Event('visibilitychange'));
  });
  await page.waitForTimeout(500);
  const hiddenCount=reads.length;
  await page.waitForTimeout(31000);
  assert.equal(reads.length,hiddenCount,'Overview read while hidden');
  await page.evaluate(()=>{
   Object.defineProperty(document,'visibilityState',{configurable:true,value:'visible'});
   document.dispatchEvent(new Event('visibilitychange'));
  });
  await page.waitForFunction(()=>document.body.innerText.includes('مساحة المتجر'));
  for(let i=0;i<50&&reads.length<hiddenCount+4;i++)await page.waitForTimeout(100);
  assert.ok(reads.length>=hiddenCount+4,'Overview did not refresh on resume');
  await context.close();
  console.log('PASS Merchant overview background pause, resume, Arabic RTL and axe');
 }finally{await browser.close()}
})().catch(error=>{console.error(error.message);process.exitCode=1});
