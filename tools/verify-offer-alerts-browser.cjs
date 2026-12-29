// Run against --offer-alert-demo and the explicitly named local synthetic database.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {execFileSync}=require('node:child_process');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,container=process.env.BTHWANI_DEMO_DB_CONTAINER;
const axe=process.env.BTHWANI_AXE_PATH,port=process.env.BTHWANI_PORT||'60279';
if(!state||!axe||!/^bthwani-live-[a-f0-9]+-development-db-1$/.test(container??'')||!/^\d+$/.test(port))
 throw Error('Provide synthetic state, development DB container, axe path and local port');
const origin=`http://customer.localhost:${port}`;
function database(sql){
 return execFileSync('docker',['exec','-i',container,'psql','-X','-qAt','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],
  {input:sql,encoding:'utf8',timeout:15000}).trim();
}
function changeOffer(price,quantity,expectedPrice,expectedQty){
 database(`
 DO $demo$
 DECLARE actor uuid; shop bigint; item bigint; stock uuid; revision bigint; movement bigint; current_price bigint; current_qty integer; result jsonb;
 BEGIN
  SELECT provider_subject INTO STRICT actor FROM identity.identity_links WHERE person_id=1;
  SELECT i.store_id,i.id,i.stock_id,i.revision,i.price_minor,s.available_qty INTO STRICT shop,item,stock,revision,current_price,current_qty
   FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
   WHERE i.request_id='00000000-0000-4000-8000-00000000d099';
  IF current_price<>${expectedPrice} OR current_qty<>${expectedQty} THEN RAISE EXCEPTION 'Synthetic offer changed outside test'; END IF;
  IF current_price<>${price} THEN
   IF catalog.update_item(actor,shop,item,revision,${price},'YER',true)<0 THEN RAISE EXCEPTION 'Price update failed'; END IF;
  END IF;
  IF current_qty<>${quantity} THEN
   SELECT max(id) INTO STRICT movement FROM inventory.movements WHERE stock_id=stock;
   result:=inventory.apply_stock_count(actor,shop,item,gen_random_uuid(),stock,NULL,NULL,false,movement,${quantity},'Synthetic alert verification');
   IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Stock count failed: %',result; END IF;
  END IF;
 END $demo$;`);
}
async function login(context){
 const [identifier,password]=fs.readFileSync(path.join(state,'customer.txt'),'utf8').trim().split('\n');
 const flow=await (await context.request.get(`${origin}/self-service/login/browser`,{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const response=await context.request.post(`${origin}/self-service/login?flow=${encodeURIComponent(flow.id)}`,{
  headers:{Accept:'application/json',Origin:origin,Referer:`${origin}/`},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(response.ok()||response.status()===303);
}
(async()=>{
 const [shop,item,price,qty]=database("SELECT i.store_id,i.id,i.price_minor,s.available_qty FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.request_id='00000000-0000-4000-8000-00000000d099';").split('|');
 assert.ok(/^\d+$/.test(shop)&&/^\d+$/.test(item));assert.equal(price,'1000');assert.equal(qty,'5');
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 let stage=0;
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  await login(context);
  const page=await context.newPage();
  await page.goto(`${origin}/store/${shop}?item=${item}`);
  const availability=page.getByTestId(`offer-alert-availability-${item}`);
  const priceAlert=page.getByTestId(`offer-alert-price-${item}`);
  await availability.getByRole('button',{name:'نبّهني عند عودة المنتج للتوفر'}).click({timeout:60000});
  await priceAlert.getByRole('button',{name:'نبّهني عند انخفاض السعر'}).click({timeout:30000});
  await availability.getByRole('button',{name:'إلغاء تنبيه المنتج'}).waitFor();
  await priceAlert.getByRole('button',{name:'إلغاء تنبيه السعر'}).waitFor();
  assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
  assert.equal(await page.getByText(/نفد المخزون|متوفر في المخزون|كمية المخزون|عدد القطع المتاحة/).count(),0);
  await page.addScriptTag({path:axe});
  const violations=await page.evaluate(async()=>(await window.axe.run(document.querySelector('[data-testid^="offer-alert-"]').parentElement,{
   runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})).violations.map(v=>v.id));
  assert.deepEqual(violations,[]);
  changeOffer(800,0,1000,5);stage=1;
  await page.goto(`${origin}/?account=1&accountSection=offerAlerts`);
  await page.getByText('تنبيه التوفر مفعّل').waitFor({timeout:60000});
  changeOffer(800,5,800,0);stage=2;
  await page.getByText('عاد العرض للتوفر').waitFor({timeout:90000});
  await page.getByText(/انخفض السعر إلى/).waitFor({timeout:90000});
  await page.getByRole('button',{name:'إزالة تنبيه السعر'}).click();
  await page.getByRole('button',{name:'إزالة تنبيه التوفر'}).click();
  await page.getByText('لا توجد تنبيهات منتجات بعد.',{exact:false}).waitFor({timeout:30000});
  changeOffer(1000,5,800,5);stage=0;
  console.log('PASS opt-in price and restock alerts, deferred out-of-stock delivery, unsubscribe, RTL and axe');
 }finally{
  if(stage===1)changeOffer(1000,5,800,0);
  if(stage===2)changeOffer(1000,5,800,5);
  await browser.close();
 }
})().catch(e=>{console.error(e.message);process.exitCode=1});
