// Run against the local --comparison-demo scenario.
const assert=require('node:assert/strict');
const path=require('node:path');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!axe||!/^\d+$/.test(port))throw Error('Provide axe path and local port');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const width=Number(process.env.BTHWANI_VIEWPORT_WIDTH||1440);
  const context=await browser.newContext({locale:'ar',viewport:{width,height:1000}});
  let reads=0;
  await context.route('**/items/*/comparison',async route=>{
   reads++;
   if(reads===1)return route.abort('failed');
   return route.continue();
  });
  const page=await context.newPage();
  await page.goto(`http://customer.localhost:${port}/?browse=1&search=1`);
  await page.getByRole('tab',{name:'المنتجات'}).click({timeout:60000});
  await page.getByLabel('البحث عن منتج في جميع المتاجر').fill('مقارنة');
  await page.getByRole('button',{name:'بحث في كل المتاجر'}).click();
  await page.getByRole('button',{name:/إضافة مقارنة عسل تجريبي/}).click({timeout:60000});
  const panel=page.getByTestId('offer-comparison');
  await panel.getByText('اختر منتجًا آخر لبدء المقارنة.').waitFor();
  await page.getByRole('button',{name:/إضافة مقارنة مربى تجريبي/}).click();
  await panel.getByText('تعذر تحديث العرض. أعد المحاولة.').waitFor({timeout:30000});
  await panel.getByRole('button',{name:'تحديث المقارنة'}).click();
  await panel.getByText('الحجم · 500 مل').waitFor({timeout:30000});
  await page.getByRole('button',{name:/إضافة مقارنة تمر تجريبي/}).click();
  await panel.getByText(/لكل كغ/).waitFor({timeout:30000});
  await panel.getByText('الحجم · غير مذكور').waitFor();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  const items=panel.locator('[data-testid^="offer-comparison-item-"]');
  assert.equal(await items.count(),3);
  const boxes=await Promise.all([0,1,2].map(i=>items.nth(i).boundingBox()));
  if(width>=900){
   assert.ok(boxes.every(b=>b&&Math.abs(b.y-boxes[0].y)<3),'Wide comparison should align products');
  }else if(width<=390){
   assert.ok(boxes.every(b=>b&&b.x>=0&&b.x+b.width<=width),'Narrow comparison should fit the viewport');
   assert.ok(boxes[0].y<boxes[1].y&&boxes[1].y<boxes[2].y,'Narrow comparison should stack products');
  }
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=>(await window.axe.run(document.querySelector('[data-testid="offer-comparison"]'),{
   runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  if(process.env.BTHWANI_COMPARISON_SCREENSHOT)await panel.screenshot({path:process.env.BTHWANI_COMPARISON_SCREENSHOT});
  await panel.getByRole('button',{name:/إزالة من المقارنة/}).first().click();
  assert.equal(await panel.getByRole('button',{name:/إزالة من المقارنة/}).count(),2);
  assert.ok(reads>=7);
  console.log('PASS comparison selection, current attributes and prices, measured units, retry, removal, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e.message);process.exitCode=1});
