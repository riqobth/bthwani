// Verify pagination and cross-period allocation using synthetic entry pages.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const {chromium}=require(process.cwd()+'/.git/bthwani-browser-tools/node_modules/playwright-core');
const port=process.env.BTHWANI_PORT || '60279';
const state=process.env.BTHWANI_SYNTHETIC_STATE;
if(!state || !/^\d+$/.test(port)) throw Error('Provide synthetic state and local port');
const origin='http://operator.localhost:'+port;
const [identifier,password]=fs.readFileSync(require('node:path').join(state,'operator.txt'),'utf8').trim().split('\n');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
  const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
  const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
  const login=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
  assert.ok(login.ok()||login.status()===303);
  const page=await context.newPage();
  const queries=[];
  const entry=id=>({id,bookId:1,entryKind:id===31?'supplier_bill':'payment',direction:'credit',periodKey:'2025-01',entryDate:'2025-01-01',amountMinor:100,currency:'YER',description:'اختبار',referenceCode:'',createdAt:'2025-01-01T00:00:00Z',allocatedMinor:0,receiptLinkCount:0});
  await page.route('**/operator/company/accounting/entries?*',async route=>{
   const q=new URL(route.request().url()).searchParams; queries.push(Object.fromEntries(q));
   const offset=Number(q.get('after')||0);
   await route.fulfill({json:{items:offset?[entry(31)]:Array.from({length:30},(_,i)=>entry(i+1)),offset,total:31,hasMore:offset===0}});
  });
  await page.goto(origin+'/#/company-accounting',{waitUntil:'domcontentloaded',timeout:120000});
  const more=page.getByRole('button',{name:'تحميل قيود إضافية',exact:true});
  await more.waitFor({timeout:60000}); await more.click();
  await page.getByRole('button',{name:'تخصيص دفعة',exact:true}).click();
  await page.getByRole('button',{name:'تحميل قيود إضافية للتخصيص'}).waitFor();
  await page.getByRole('button',{name:'تحميل قيود إضافية للتخصيص'}).click();
  await page.locator('.ant-modal').getByText('الفاتورة / استحقاق الأجر').waitFor();
  await page.locator('.ant-modal').getByRole('combobox').first().click();
  await page.getByText(/#31 فاتورة مورد/).waitFor();
  assert.ok(queries.some(q=>q.after==='30'&&q.period));
  assert.ok(queries.some(q=>!q.period&&Number(q.after||0)===0));
  assert.ok(queries.some(q=>q.after==='30'&&!q.period));
  assert.equal(await page.locator('.ant-modal').evaluate(el=>getComputedStyle(el).direction==='rtl'||!!el.closest('[dir="rtl"]')),true);
  console.log('PASS company accounting pagination and cross-period allocation browser');
 }finally{await browser.close();}
})().catch(e=>{console.error(e.stack);process.exitCode=1;});
