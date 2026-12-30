// Send one synthetic inquiry to the selected local Store and open it from the bell.
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const merchant=await login(browser,'merchant'),customer=await login(browser,'customer');
  const workspaces=await merchant.context.request.get(merchant.origin+'/me/store-workspaces');
  assert.ok(workspaces.ok());const stores=(await workspaces.json()).filter(s=>s.access==='owner');
  const [store,other]=stores;assert.ok(store&&other,'Two synthetic owned Stores required');
  const body='استفسار تجريبي '+randomUUID();
  const sent=await customer.context.request.post(customer.origin+'/stores/'+store.storeId+'/my-inquiry',{
   headers:{Origin:customer.origin},data:{requestId:randomUUID(),body}});
  assert.ok(sent.ok(),'Send synthetic inquiry '+sent.status());
  const {page,origin}=merchant;
  await page.route(/\/stores\/\d+\/(?:order-attention-notifications|order-message-notifications|reorder-alerts|lot-expiry-alerts)|\/inquiry-notifications/,route=>{
   const url=new URL(route.request().url());
   if(!url.pathname.startsWith('/stores/'+other.storeId+'/')&&url.searchParams.get('storeId')!==String(other.storeId))return route.continue();
   const paged=/reorder-alerts|lot-expiry-alerts/.test(url.pathname);
   return route.fulfill({json:paged?{items:[],next:null}:{items:[],more:false}});
  });
  await page.goto(origin);
  await page.getByRole('button',{name:'تغيير المتجر'}).click({timeout:60000});
  await page.getByRole('button',{name:store.name,exact:true}).first().click();
  const bell=page.getByRole('button',{name:'الإشعارات، توجد إشعارات جديدة'});
  await bell.waitFor({timeout:30000});
  await page.getByRole('button',{name:'تغيير المتجر'}).click();
  await page.getByRole('button',{name:other.name,exact:true}).first().click();
  await page.getByRole('button',{name:'الإشعارات',exact:true}).first().waitFor({timeout:30000});
  await page.getByRole('button',{name:'تغيير المتجر'}).click();
  await page.getByRole('button',{name:store.name,exact:true}).first().click();
  await bell.waitFor({timeout:30000});await bell.click();
  const panel=page.getByTestId('inquiry-notification-history').first();
  await panel.getByRole('button',{name:/استفسار رقم/}).first().click({timeout:30000});
  await page.getByTestId('store-inquiry-inbox').waitFor({timeout:30000});
  await page.getByTestId('store-inquiry-panel').getByText(body,{exact:true}).waitFor();
  await audit(page,page.getByTestId('store-inquiry-inbox'));
  console.log('PASS real scoped Merchant inquiry notification, bell, direct thread, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
