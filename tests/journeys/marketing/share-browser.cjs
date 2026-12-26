// Read-only against a live synthetic profile with a published Store and stocked offer.
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const fs=require('node:fs');
const assert=require('node:assert/strict');
const button=(page,name)=>page.getByRole('button',{name,exact:true});
(async()=>{
 const dir=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
 const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 assert.ok(dir&&/^\d+$/.test(port));
 const browser=await launchBrowser();
 try{
  const merchant=await browser.newPage();
  const customer=await browser.newPage({viewport:{width:390,height:844}});
  const origin='http://customer.localhost:'+port;
  const [email,password]=fs.readFileSync(dir+'/merchant.txt','utf8').trim().split('\n');
  await customer.addInitScript(()=>Object.defineProperty(navigator,'share',{value:async data=>{window.shared=data.url}}));
  await merchant.addInitScript(()=>{
   Object.defineProperty(navigator,'share',{value:undefined});
   Object.defineProperty(navigator,'clipboard',{value:{writeText:async text=>{window.copied=text}}});
  });
  await merchant.goto('http://merchant.localhost:'+port);
  await merchant.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await merchant.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await merchant.getByText('دخول',{exact:true}).click();
  await button(merchant,'نظرة عامة').waitFor();
  const stores=await (await merchant.request.get(new URL('/stores',merchant.url()).href)).json();
  const published=await (await customer.request.get(origin+'/public/stores')).json();
  const store=stores.find(s=>published.some(p=>p.id===s.id));
  assert.ok(store);
  const link=origin+'/store/'+store.id;
  await openMerchantSection(merchant,'التسويق',store.name);
  const read=url=>url.pathname==='/public/stores/'+store.id;
  await merchant.route(read,route=>route.fulfill({status:404}));
  await button(merchant,'مشاركة المتجر').click();
  await button(merchant,'إعادة التحقق').waitFor();
  assert.equal(await merchant.getByText(link,{exact:true}).count(),0);
  await merchant.unroute(read);
  await button(merchant,'إعادة التحقق').click();
  await merchant.getByText(link,{exact:true}).waitFor();
  await button(merchant,'نسخ رابط المتجر').click();
  assert.equal(await merchant.evaluate(()=>window.copied),link);
  const qr=require('node:module').createRequire(require.resolve('../../../packages/ui-expo/package.json'))('qrcode-generator')(0,'M');
  qr.addData(link,'Byte');qr.make();
  const size=qr.getModuleCount();
  const matrix=await merchant.getByTestId('qr-code').evaluate((node,count)=>{
   const box=node.getBoundingClientRect();
   const step=box.width/(count+8);
   return Array.from(node.children,row=>{
    const runs=Array.from(row.children,run=>run.getBoundingClientRect());
    return Array.from({length:count},(_,col)=>{
     const x=box.left+(col+4.5)*step;
     return runs.some(rect=>rect.left<=x&&x<rect.right);
    });
   });
  },size);
  assert.deepEqual(matrix,Array.from({length:size},(_,i)=>Array.from({length:size},(_,j)=>qr.isDark(i,j))));
  const [offer]=await (await customer.request.get(origin+'/public/stores/'+store.id+'/items')).json();
  assert.ok(offer);
  await customer.goto(link+'?from=campaigns');
  await button(customer,'مشاركة المتجر').click();
  assert.equal(await customer.evaluate(()=>window.shared),link);
  await button(customer,'تفاصيل '+offer.title).first().click();
  await button(customer,'مشاركة المنتج').click();
  const product=await customer.evaluate(()=>window.shared);
  assert.equal(product,link+'?item='+offer.id);
  await customer.goto(product);
  await customer.reload();
  await button(customer,'مشاركة المنتج').waitFor();
  await customer.getByText(offer.title,{exact:true}).last().waitFor();
  const lookup=url=>url.pathname==='/public/stores/'+store.id+'/items'&&url.searchParams.has('itemIds');
  await customer.route(lookup,route=>route.fulfill({status:503}));
  await customer.goto(link+'?item=9007199254740991');
  await button(customer,'إعادة تحميل المنتج').waitFor();
  await customer.unroute(lookup);
  await button(customer,'إعادة تحميل المنتج').click();
  await customer.getByText('المنتج غير متاح حاليًا.').waitFor();
  console.log('PASS store visibility recovery, share payloads, product reload and missing item');
 }finally{await browser.close()}
})();
