const {chromium}=require('playwright');
const fs=require('fs');
const assert=require('node:assert/strict');

async function verify(){
 const root=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
 const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!root||!/^\d+$/.test(port))throw new Error('Synthetic preview configuration required');
 const browser=await chromium.launch({channel:'chrome',headless:true,chromiumSandbox:true});
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});
  const origin='http://customer.localhost:'+port;
  const [email,password]=fs.readFileSync(root+'/customer.txt','utf8').trim().split('\n');
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
  const request=page.context().request;
  const stores=await (await request.get(origin+'/public/stores')).json();
  let store,offer;
  for(const candidate of stores){
   if(!candidate.acceptingOrders)continue;
   const r=await request.get(origin+'/public/stores/'+candidate.id+'/items');
   if(!r.ok())continue;
   const items=await r.json();
   const item=items.find(x=>x.stockQty>0);
   if(item){store=candidate;offer=item;break}
  }
  assert.ok(store&&offer,'An open synthetic Store with stock is required');
  await page.goto(origin+'/store/'+store.id);
  await page.getByLabel('إضافة '+offer.title,{exact:true}).click();
  await page.getByText('سلة المتجر',{exact:true}).waitFor();
  const search=page.getByLabel('البحث في منتجات المتجر',{exact:true});
  await search.fill('zzzz-no-matching-offer');
  await page.getByText('لا توجد منتجات مطابقة للبحث.',{exact:true}).waitFor();
  await page.getByText('سلة المتجر',{exact:true}).waitFor();
  await page.getByText('مسح بحث المنتجات',{exact:true}).click();
  await page.getByLabel('إضافة '+offer.title,{exact:true}).waitFor();
  await page.getByText('إزالة '+offer.title+' من السلة',{exact:true}).click();
  console.log('PASS authenticated offer search preserves the cart and clears the filter');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error(e.message.replace(/[^\n]*password[^\n]*/gi,'[redacted]'));process.exitCode=1});
