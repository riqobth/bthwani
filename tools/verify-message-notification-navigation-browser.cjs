// Exercise real local synthetic order-message notifications for both roles.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {randomUUID}=require('node:crypto');
const {chromium,login,audit}=require('./browser-synthetic-session.cjs');
const order=Number(process.env.BTHWANI_ORDER_ID||3);
async function api(url,body,token){
 const r=await fetch(url,{method:body?'POST':'GET',headers:{...(body?{'Content-Type':'application/json'}:{}),
  ...(token?{'X-Session-Token':token}:{})},...(body?{body:JSON.stringify(body)}:{})});
 if(!r.ok)throw Error('Local request failed '+r.status+' '+new URL(url).pathname);
 return r.json();
}
async function token(role){
 const [identifier,password]=fs.readFileSync(path.join(process.env.BTHWANI_SYNTHETIC_STATE,role+'.txt'),'utf8').trim().split('\n');
 const identity='http://127.0.0.1:60281';
 const flow=await api(identity+'/self-service/login/api');
 return (await api(identity+'/self-service/login?flow='+flow.id,{method:'password',identifier,password})).session_token;
}
(async()=>{
 if(!Number.isSafeInteger(order)||order<1)throw Error('Invalid synthetic order');
 const customer=await token('customer'),merchant=await token('merchant'),base='http://127.0.0.1:60282';
 const detail=await api(base+'/orders/'+order,null,customer),store=detail.storeId;
 assert.ok(['pending','accepted','ready'].includes(detail.status));
 const merchantText='رسالة تاجر تجريبية '+randomUUID(),customerText='رسالة عميل تجريبية '+randomUUID();
 await api(base+'/stores/'+store+'/orders/'+order+'/messages',{requestId:randomUUID(),body:merchantText},merchant);
 const browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
 try{
  const c=await login(browser,'customer');await c.page.goto(c.origin);
  await c.page.getByRole('button',{name:/^الإشعارات(?:[، (]|$)/}).first().click({timeout:60000});
  const cp=c.page.getByTestId('order-message-notifications');
  await cp.getByRole('button',{name:new RegExp('طلب رقم '+order+' · رسائل غير مقروءة')}).click({timeout:30000});
  const conversation=c.page.getByTestId('order-conversation-'+order);
  await conversation.getByText(merchantText).waitFor({timeout:30000});await audit(c.page,conversation);
  await conversation.getByRole('button',{name:'تحديد الرسائل كمقروءة'}).click();
  await c.page.getByRole('button',{name:'العودة إلى الإشعارات'}).click();
  await c.page.getByTestId('customer-notification-center').waitFor({timeout:30000});
  await api(base+'/orders/'+order+'/conversation/messages',{requestId:randomUUID(),body:customerText},customer);
  const m=await login(browser,'merchant');await m.page.goto(m.origin);
  await m.page.getByRole('button',{name:/^الإشعارات(?:[، (]|$)/}).first().click({timeout:60000});
  const mp=m.page.getByTestId('order-message-notifications');
  await mp.getByRole('button',{name:new RegExp('طلب رقم '+order+' · رسائل غير مقروءة')}).click({timeout:30000});
  const merchantConversation=m.page.getByTestId('order-conversation-'+order);
  await merchantConversation.getByText(customerText).waitFor({timeout:30000});await audit(m.page,merchantConversation);
  assert.equal(await m.page.getByText('نتيجة البحث عن الطلب رقم '+order).count(),1);
  console.log('PASS real synthetic Customer and Merchant message navigation, exact order, RTL and axe');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
