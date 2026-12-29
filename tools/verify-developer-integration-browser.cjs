// Run with --developer-demo and a synthetic accepted order. This test marks
// that order ready and revokes the credentials and endpoint it creates.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const http=require('node:http');
const crypto=require('node:crypto');
const {chromium}=require(process.env.BTHWANI_PLAYWRIGHT_MODULE||path.join(process.cwd(),'.git/bthwani-browser-tools/node_modules/playwright-core'));
const state=process.env.BTHWANI_SYNTHETIC_STATE,port=process.env.BTHWANI_PORT||'60279';
const order=Number(process.env.ORDER_ID),store=Number(process.env.STORE_ID),revision=process.env.ORDER_REVISION;
if(!state||!/^\d+$/.test(port)||!Number.isSafeInteger(order)||order<1||!Number.isSafeInteger(store)||store<1||!/^\d+$/.test(revision||''))throw Error('Provide synthetic state, order, store and revision');
async function login(browser,role){
 const context=await browser.newContext({locale:'ar',viewport:{width:1440,height:1000}});
 const origin=`http://${role}.localhost:${port}`;
 const [identifier,password]=fs.readFileSync(path.join(state,role+'.txt'),'utf8').trim().split('\n');
 const flow=await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
 const csrf_token=flow.ui.nodes.find(n=>n.attributes.name==='csrf_token').attributes.value;
 const res=await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
  headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},data:{method:'password',identifier,password,csrf_token},maxRedirects:0});
 assert.ok(res.ok()||res.status()===303);
 return {context,origin,headers:{Origin:origin,Referer:origin+'/'}};
}
async function request(context,url,options,status){
 const res=await context.request.fetch(url,options);
 assert.equal(res.status(),status,`Unexpected status for ${new URL(url).pathname}`);
 return res;
}
(async()=>{
 let secret='',attempts=[],effects=new Set(),credential,endpoint,operator,browser;
 const receiver=http.createServer((req,res)=>{
  const chunks=[];req.on('data',c=>chunks.push(c));req.on('end',()=>{
   const body=Buffer.concat(chunks),id=req.headers['x-bthwani-event-id'],ts=req.headers['x-bthwani-timestamp'];
   const sig='sha256='+crypto.createHmac('sha256',secret).update(ts+'.'+id+'.').update(body).digest('hex');
   if(!secret||sig!==req.headers['x-bthwani-signature']){res.writeHead(401).end();return}
   const event=JSON.parse(body.toString());
   if(event.eventId!==id||event.data.orderId!==order){res.writeHead(400).end();return}
   attempts.push(id);
   if(attempts.length===1){res.writeHead(500).end();return}
   effects.add(id);res.writeHead(200).end();
  });
 });
 await new Promise(resolve=>receiver.listen(0,'127.0.0.1',resolve));
 try{
  browser=await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
  operator=await login(browser,'operator');
  const page=await operator.context.newPage();
  await page.goto(operator.origin);
  await page.getByRole('button',{name:'إدارة المنصة',exact:true}).click();
  await page.getByRole('button',{name:'إدارة المطورين',exact:true}).click();
  await page.getByText('إنشاء مفتاح API جديد').waitFor();
  await page.getByText('نقاط Webhook',{exact:true}).click();
  await page.getByText('تسجيل نقطة Webhook جديدة').waitFor();
  const post=async(p,data,status=201)=>request(operator.context,operator.origin+p,{method:'POST',headers:operator.headers,data},status);
  credential=await (await post('/operator/developer/credentials',{requestId:crypto.randomUUID(),ownerScope:'store:'+store,scopes:['orders:read']})).json();
  const denied=await (await post('/operator/developer/credentials',{requestId:crypto.randomUUID(),ownerScope:'store:'+store,scopes:['webhooks:manage']})).json();
  try{
   await request(operator.context,`http://127.0.0.1:60282/developer/v1/orders`,{headers:{Authorization:'Bearer '+denied.token}},403);
  }finally{await post('/operator/developer/credentials/'+denied.id+'/revoke',{revision:1},200)}
  const orders=await (await request(operator.context,'http://127.0.0.1:60282/developer/v1/orders',{headers:{Authorization:'Bearer '+credential.token}},200)).json();
  assert.ok(orders.items.some(o=>o.orderId===order&&o.storeId===store));
  endpoint=await (await post('/operator/developer/webhooks',{requestId:crypto.randomUUID(),ownerScope:'store:'+store,
   destinationUrl:'http://127.0.0.1:'+receiver.address().port+'/hook',events:['order.status_changed']})).json();
  secret=endpoint.signingSecret;
  const merchant=await login(browser,'merchant');
  await request(merchant.context,merchant.origin+`/stores/${store}/orders/${order}/transition`,{
   method:'POST',headers:merchant.headers,data:{action:'mark_ready',revision}},200);
  const deadline=Date.now()+90000;
  while(effects.size===0&&Date.now()<deadline)await new Promise(r=>setTimeout(r,1000));
  assert.equal(effects.size,1,'Signed retry did not complete');
  assert.equal(attempts.length,2);assert.equal(attempts[0],attempts[1]);
  await page.getByRole('button',{name:'تحديث بيانات المطورين'}).click();
  await page.getByText('سجل التسليم المحجوب',{exact:true}).click();
  const delivered=page.getByRole('row').filter({hasText:attempts[0]}).filter({hasText:'delivered'});
  await delivered.waitFor();
  assert.ok((await delivered.innerText()).includes('200'));
  await post('/operator/developer/credentials/'+credential.id+'/revoke',{revision:1},200);
  await request(operator.context,'http://127.0.0.1:60282/developer/v1/orders',{headers:{Authorization:'Bearer '+credential.token}},401);
  credential=null;
  console.log('PASS scoped order read, denial, signed retry, stable event identity and revocation');
 }finally{
  if(operator&&credential)await operator.context.request.post(operator.origin+'/operator/developer/credentials/'+credential.id+'/revoke',{headers:operator.headers,data:{revision:1}});
  if(operator&&endpoint)await operator.context.request.post(operator.origin+'/operator/developer/webhooks/'+endpoint.id+'/revoke',{headers:operator.headers,data:{revision:1}});
  if(browser)await browser.close();
  await new Promise(resolve=>receiver.close(resolve));
 }
})().catch(e=>{console.error(e.message);process.exitCode=1});
