const {chromium}=require('playwright');
const fs=require('fs');
const assert=require('node:assert/strict');

async function verify(){
 const root=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR;
 const port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!root||!/^\d+$/.test(port))throw new Error('Synthetic preview configuration required');
 const browser=await chromium.launch({channel:'chrome',headless:true,chromiumSandbox:true});
 try{
  const page=await browser.newPage({timezoneId:'America/New_York',locale:'en-US'});
  const origin='http://customer.localhost:'+port;
  const [email,password]=fs.readFileSync(root+'/customer.txt','utf8').trim().split('\n');
  await page.goto(origin);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await page.getByText('دخول',{exact:true}).click();
  await page.getByText('تسجيل الخروج',{exact:true}).waitFor();
  const request=page.context().request;
  const orders=await (await request.get(origin+'/orders/page?state=all')).json();
  let order,message;
  for(const candidate of orders.items){
   const r=await request.get(origin+'/orders/'+candidate.id+'/conversation/messages');
   if(!r.ok())continue;
   const messages=await r.json();
   if(messages.items.length){order=candidate;message=messages.items[0];break;}
  }
  if(!message){
   const active=orders.items.find(o=>['pending','accepted','ready'].includes(o.status));
   assert.ok(active,'An active synthetic order is required');
   const input={requestId:require('node:crypto').randomUUID(),body:'رسالة اختبار توقيت العرض'};
   const result=await page.evaluate(async({id,input})=>{
    const r=await fetch('/orders/'+id+'/conversation/messages',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(input)});
    return {status:r.status,data:await r.json()};
   },{id:active.id,input});
   assert.equal(result.status,200);
   order=active;message=result.data;
  }
  await page.goto(origin+'/?conversation='+order.id);
  await page.getByText(message.body,{exact:true}).first().waitFor();
  const expected=await page.evaluate(value=>{
   const cycle=new Intl.DateTimeFormat().resolvedOptions().hourCycle;
   return new Intl.DateTimeFormat('ar-YE',{calendar:'gregory',timeZone:'Asia/Aden',
    year:'numeric',month:'short',day:'numeric',hour:'numeric',minute:'2-digit',
    ...(cycle?{hour12:cycle.startsWith('h2')?false:true}:{})
   }).format(new Date(value));
  },message.sentAt);
  await page.getByText(expected,{exact:true}).first().waitFor();
  console.log('PASS authenticated order timestamp uses Aden time and device clock preference');
 }finally{await browser.close()}
}
verify().catch(e=>{console.error(e.message.replace(/[^\n]*password[^\n]*/gi,'[redacted]'));process.exitCode=1});
