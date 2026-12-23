const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const {openMerchantSection}=require('../_shared/merchant-navigation.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {default:AxeBuilder}=require('@axe-core/playwright');
async function verify(){
 const [origin,email,password,storeName,storeId,itemId,aliasId,independentId]=JSON.parse(readFileSync(0,'utf8'));
 const browser=await launchBrowser(),coverage=new BrowserCoverage();
 try{
  const context=await browser.newContext({viewport:{width:400,height:844}});
  const page=await context.newPage();
  await serveFixtureRole(page,origin,'merchant');await coverage.start(page,'merchant',origin);
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني').fill(email);
  await page.getByLabel('كلمة المرور').fill(password);
  await page.getByRole('button',{name:'دخول',exact:true}).click();
  await openMerchantSection(page,'المنتجات والمخزون',storeName);
  const row=page.getByTestId(`catalog-offer-${itemId}`);
  await row.getByRole('button',{name:'عرض المخزون — خبز بر',exact:true}).click();
  const panel=row.getByTestId('purchase-orders');
  const endpoint=`/stores/${storeId}/items/${itemId}/replenishment-evidence`;
  let fail=true,posts=0;
  await page.route(u=>u.pathname===endpoint,async route=>{
   if(fail){fail=false;await route.abort()}else await route.continue();
  });
  page.on('request',r=>{if(r.method()==='POST'&&new URL(r.url()).pathname.endsWith('/purchase-orders'))posts++});
  await panel.getByRole('button',{name:'عرض تقدير إعادة الطلب',exact:true}).click();
  await panel.getByText('تعذر تحميل بيانات التقدير. أعد المحاولة.',{exact:true}).waitFor();
  await panel.getByRole('button',{name:'عرض تقدير إعادة الطلب',exact:true}).click();
  await panel.getByText('المتاح للبيع في المواقع النشطة · 6 رغيف',{exact:true}).waitFor();
  await panel.getByLabel('مدة التوريد بالأيام').focus();
  await page.keyboard.press('Tab');
  assert.equal(await panel.getByLabel('أيام التغطية').evaluate(el=>el===document.activeElement),true);
  await panel.getByLabel('مدة التوريد بالأيام').fill('٢٨');
  await panel.getByLabel('أيام التغطية').fill('٢٨');
  assert.equal(await panel.getByRole('button',{name:'استخدام الكمية في أمر شراء',exact:true}).count(),0);
  await panel.getByLabel('الوارد المتوقع خلال الفترة').fill('٣');
  assert.equal(await panel.getByRole('button',{name:'استخدام الكمية في أمر شراء',exact:true}).count(),0);
  await panel.getByLabel('الوارد المتوقع خلال الفترة').fill('١');
  await panel.getByText('الكمية المقترحة · 1 رغيف',{exact:true}).waitFor();
  const accessibility=await new AxeBuilder({page}).include('[data-testid="purchase-orders"]')
   .withTags(['wcag2a','wcag2aa','wcag21a','wcag21aa','wcag22aa']).analyze();
  assert.deepEqual(accessibility.violations.map(v=>({id:v.id,targets:v.nodes.map(n=>n.target)})),[]);
  if(process.env.BTHWANI_CATALOGUE_SCREENSHOTS)
   await page.screenshot({path:`${process.env.BTHWANI_CATALOGUE_SCREENSHOTS}/merchant-replenishment.png`});
  // A concurrent authorized purchase changes the evidence before prefill.
  const concurrent=await page.request.post(`${origin}/stores/${storeId}/items/${itemId}/purchase-orders`,{
   headers:{Origin:origin},data:{requestId:randomUUID(),supplier:'مورد سابق',quantity:3},
  });
  assert.equal(concurrent.status(),200);
  await panel.getByRole('button',{name:'استخدام الكمية في أمر شراء',exact:true}).click();
  await panel.getByText('تغيرت بيانات المخزون أو الشراء. راجع التقدير المحدث.',{exact:true}).waitFor();
  assert.equal(await panel.getByLabel('الكمية',{exact:true}).inputValue(),'');
  assert.equal(await panel.getByLabel('الوارد المتوقع خلال الفترة').inputValue(),'');
  await panel.getByLabel('الوارد المتوقع خلال الفترة').fill('١');
  await panel.getByRole('button',{name:'استخدام الكمية في أمر شراء',exact:true}).click();
  await page.waitForFunction(()=>Array.from(document.querySelectorAll('input')).some(x=>x.getAttribute('aria-label')==='الكمية'&&x.value==='1'));
  assert.equal(await panel.getByLabel('الكمية',{exact:true}).inputValue(),'1');
  // Shared stock must not carry a reviewed form into a different offer.
  await panel.getByRole('button',{name:'عرض الموردين',exact:true}).click();
  await panel.getByRole('button',{name:'مورد التقدير',exact:true}).click();
  await panel.getByRole('button',{name:'مراجعة أمر الشراء',exact:true}).click();
  await panel.getByText('تأكيد شراء 1 رغيف · مورد التقدير؟',{exact:true}).waitFor();
  const alias=page.getByTestId(`catalog-offer-${aliasId}`);
  await alias.getByRole('button',{name:'عرض المخزون — خبز بر',exact:true}).click();
  const aliasPanel=alias.getByTestId('purchase-orders');
  await aliasPanel.getByLabel('الكمية',{exact:true}).waitFor();
  assert.equal(await aliasPanel.getByLabel('الكمية',{exact:true}).inputValue(),'');
  assert.equal(await aliasPanel.getByRole('button',{name:'تأكيد',exact:true}).count(),0);
  await row.getByRole('button',{name:'عرض المخزون — خبز بر',exact:true}).click();
  await panel.getByRole('button',{name:'عرض تقدير إعادة الطلب',exact:true}).click();
  await panel.getByLabel('مدة التوريد بالأيام').fill('٢٨');
  await panel.getByLabel('أيام التغطية').fill('٢٨');
  await panel.getByLabel('الوارد المتوقع خلال الفترة').fill('١');
  await panel.getByRole('button',{name:'استخدام الكمية في أمر شراء',exact:true}).click();
  await page.waitForFunction(()=>Array.from(document.querySelectorAll('input')).some(x=>x.getAttribute('aria-label')==='الكمية'&&x.value==='1'));
  await panel.getByRole('button',{name:'عرض الموردين',exact:true}).click();
  await panel.getByRole('button',{name:'مورد التقدير',exact:true}).click();
  await panel.getByRole('button',{name:'مراجعة أمر الشراء',exact:true}).click();
  await panel.getByText('تأكيد شراء 1 رغيف · مورد التقدير؟',{exact:true}).waitFor();
  assert.equal(posts,0);
  const confirmed=page.waitForResponse(r=>r.request().method()==='POST'&&
   new URL(r.url()).pathname.endsWith('/purchase-orders'));
  await panel.getByRole('button',{name:'تأكيد',exact:true}).click();
  const response=await confirmed;
  assert.equal(response.status(),200);
  const original=response.request().postDataJSON(),receipt=await response.json();
  assert.ok(original.reviewedStockId&&original.reviewedUnitEpoch);
  assert.equal(receipt.stockId,original.reviewedStockId);
  await panel.getByText('سُجّل أمر الشراء.',{exact:true}).waitFor();
  assert.equal(posts,1);
  await panel.getByRole('button',{name:'عرض تقدير إعادة الطلب',exact:true}).waitFor();
  // Reverting the unit must still invalidate a new request using the old review.
  const itemURL=`${origin}/stores/${storeId}/items/${independentId}`;
  const items=await (await page.request.get(`${origin}/stores/${storeId}/items`)).json();
  const item=items.find(v=>v.id===independentId);
  assert.ok(item);
  const evidence=await (await page.request.get(`${itemURL}/replenishment-evidence`)).json();
  const purchaseURL=`${itemURL}/purchase-orders`;
  const reviewed={...original,requestId:randomUUID(),reviewedStockId:evidence.stockId,reviewedUnitEpoch:evidence.unitEpoch};
  const created=await page.request.post(purchaseURL,{headers:{Origin:origin},data:reviewed});
  assert.equal(created.status(),200);
  const independentReceipt=await created.json();
  const edit=async (v,unit)=>{
   const r=await page.request.put(itemURL,{headers:{Origin:origin},data:{
    title:v.title,unit,priceMinor:v.priceMinor,currency:v.currency,stockQty:v.stockQty,
    available:v.available,revision:v.revision,
   }});
   assert.equal(r.status(),200);
   return r.json();
  };
  const changed=await edit(item,'كيس');
  await edit(changed,item.unit);
  const stale=await page.request.post(purchaseURL,{headers:{Origin:origin},data:{...reviewed,requestId:randomUUID()}});
  assert.equal(stale.status(),409);
  const replay=await page.request.post(purchaseURL,{headers:{Origin:origin},data:reviewed});
  assert.equal(replay.status(),200);
  assert.deepEqual(await replay.json(),independentReceipt);
  await coverage.checkpoint(page);
  console.log('Merchant replenishment advice, retry, reviewed purchase and invalidation passed');
 }finally{try{await coverage.finishAll()}finally{await browser.close()}}
}
verify().catch(e=>{console.error('Replenishment browser:',e);process.exitCode=1});
