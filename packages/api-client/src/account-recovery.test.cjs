const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {productClient,ServiceError}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
const id='11111111-1111-4111-8111-111111111111', identity='22222222-2222-4222-8222-222222222222';
const ui={nodes:[{attributes:{name:'csrf_token',value:'synthetic-csrf'}}]};
const recovery=state=>({id,type:'browser',state,ui});
const settings=(identityId=identity,state='show_form')=>({id,type:'browser',state,ui,identity:{id:identityId,traits:{email:'test@example.test'}}});
const browser=()=>productClient('http://127.0.0.1:1','http://127.0.0.1:1','browser');
const original=global.fetch;
const failure=status=>e=>e instanceof ServiceError&&e.status===status;
test('browser recovery sends secrets only in POST bodies and binds the settings response',async()=>{
 const calls=[];
 global.fetch=async(url,options)=>{
  calls.push({url,options});
  const u=new URL(url);
  if(u.pathname.endsWith('/recovery/browser'))return Response.json(recovery('choose_method'));
  if(u.pathname.endsWith('/recovery')) {
   const body=JSON.parse(options.body);
   assert.equal(body.csrf_token,'synthetic-csrf');
   if(body.email)return Response.json(recovery('sent_email'));
   assert.equal(body.code,'123456');
   return Response.json({redirect_browser_to:'http://127.0.0.1:1/settings?flow='+id},{status:422});
  }
  if(u.pathname.endsWith('/settings/flows'))return Response.json(settings());
  if(u.pathname.endsWith('/settings'))return Response.json(settings(identity,'success'));
  throw new Error('unexpected route');
 };
 try{
  const client=browser(), flow=await client.recoveryStart();
  const sent=await client.recoverySend(flow,'test@example.test');
  assert.equal(await client.recoveryVerify(sent,'123456'),id);
  const bound=await client.recoverySettings(id);
  await client.recoveryPassword(bound,'synthetic-password');
  assert.equal(calls.length,5);
  for(const {url,options} of calls){
   assert(!url.includes('123456')&&!url.includes('synthetic-password'));
   assert.equal(options.credentials,'same-origin');
   assert.equal(options.redirect,'error');
  }
  assert.equal(new URL(calls[3].url).searchParams.get('id'),id);
  assert.equal(new URL(calls[4].url).searchParams.get('flow'),id);
 }finally{global.fetch=original}
});
test('reject malformed recovery redirects, changed identity and native calls',async()=>{
 const client=browser(), flow={id,csrf:'synthetic-csrf',state:'sent_email'};
 try{
  for(const redirect of ['https://evil.test/login?flow='+id,'https://evil.test/settings?flow='+id,
   'http://127.0.0.1:1/settings?flow=bad','http://127.0.0.1:1/settings?flow='+id+'&flow='+id,
   'http://127.0.0.1:1/settings?flow='+id+'&return_to=https://evil.test',
   'http://user@127.0.0.1:1/settings?flow='+id,'http://127.0.0.1:1/settings?flow='+id+'#secret']){
   global.fetch=async()=>Response.json({redirect_browser_to:redirect},{status:422});
   await assert.rejects(client.recoveryVerify(flow,'123456'),failure(503));
  }
  global.fetch=async()=>Response.json(settings('33333333-3333-4333-8333-333333333333','success'));
  await assert.rejects(client.recoveryPassword({id,csrf:'synthetic-csrf',identityId:identity,email:'test@example.test'},'secret'),failure(503));
  global.fetch=async()=>{throw new Error('network must not be called')};
  const native=productClient('http://127.0.0.1:1','http://127.0.0.1:1','native');
  await assert.rejects(native.recoveryStart(),failure(400));
  await assert.rejects(client.recoverySettings('invalid'),failure(400));
 }finally{global.fetch=original}
});
test('invalid or missing CSRF and uncertain writes never trigger a retry',async()=>{
 let calls=0;
 try{
  global.fetch=async()=>Response.json({...recovery('choose_method'),ui:{nodes:[]}});
  await assert.rejects(browser().recoveryStart(),failure(503));
  global.fetch=async()=>{calls++;throw new Error('lost response')};
  await assert.rejects(browser().recoveryPassword({id,csrf:'synthetic-csrf',identityId:identity,email:'test@example.test'},'secret'));
  assert.equal(calls,1);
 }finally{global.fetch=original}
});
test('refreshing a rejected settings form cannot switch the recovered identity',async()=>{
 try{
  global.fetch=async()=>Response.json(settings('33333333-3333-4333-8333-333333333333'));
  await assert.rejects(browser().recoverySettings(id,identity),failure(503));
  global.fetch=async()=>Response.json(settings());
  assert.equal((await browser().recoverySettings(id,identity)).identityId,identity);
 }finally{global.fetch=original}
});
test('recovery settings binding is one-time, expires and rejects another flow',()=>{
 const {rememberRecoveryFlow,consumeRecoveryFlow}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/recovery-binding.js'));
 const map=new Map(),storage={getItem:k=>map.get(k)??null,setItem:(k,v)=>map.set(k,v),removeItem:k=>map.delete(k)};
 rememberRecoveryFlow(id,storage,1000);
 assert.equal(consumeRecoveryFlow(id,storage,1001),true);
 assert.equal(consumeRecoveryFlow(id,storage,1002),false);
 rememberRecoveryFlow(id,storage,1000);
 assert.equal(consumeRecoveryFlow(identity,storage,1001),false);
 assert.equal(consumeRecoveryFlow(id,storage,1001),false);
 rememberRecoveryFlow(id,storage,1000);
 assert.equal(consumeRecoveryFlow(id,storage,601001),false);
 assert.throws(()=>rememberRecoveryFlow('not-a-flow',storage,1000),failure(400));
 const unavailable={getItem:()=>{throw Error()},setItem:()=>{throw Error()},removeItem:()=>{throw Error()}};
 assert.equal(consumeRecoveryFlow(id,unavailable),false);
 assert.throws(()=>rememberRecoveryFlow(id,unavailable),failure(503));
});
test('recovered logout verifies identity before the scoped write and accepts a confirmed signed-out state',async()=>{
 const {createHash}=require('node:crypto');
 const scope=id=>createHash('sha256').update('merchant-draft:'+id).digest('hex');
 let current=identity,calls=[];
 global.fetch=async req=>{
  const url=new URL(req.url);calls.push([req.method,url.pathname]);
  if(url.pathname==='/me')return Response.json({}, {headers:{'X-Merchant-Context':scope(current)}});
  if(url.pathname==='/me/logout'){
   assert.equal(req.headers.get('X-Merchant-Context'),scope(identity));
   return new Response(null,{status:204});
  }
  throw Error('unexpected');
 };
 try{
  await browser().logoutRecoveredIdentity(identity);
  assert.deepEqual(calls,[['GET','/me'],['POST','/me/logout']]);
  current=id;calls=[];
  await assert.rejects(browser().logoutRecoveredIdentity(identity),failure(403));
  assert.deepEqual(calls,[['GET','/me']]);
  global.fetch=async()=>new Response(null,{status:401});
  await browser().logoutRecoveredIdentity(identity);
 }finally{global.fetch=original}
});
