const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const output=process.env.BTHWANI_CLIENT_TEST_OUTPUT;
const {restoreBrowserSession}=require(path.join(output,'apps/merchant/src/features/auth/browser-session.js'));
const {productClient:merchantClient,ServiceError}=require(path.join(output,'packages/api-client/src/index.js'));
const fixture=[{id:7,name:'Synthetic Store'}];

test('browser restore uses only an explicit browser session and current scoped result',async()=>{
 const result=await restoreBrowserSession(async session=>{
  assert.deepEqual(session,{mode:'browser'});
  return fixture;
 });
 assert.deepEqual(result,{state:'authenticated',session:{mode:'browser'},stores:fixture,denied:false});
});
test('empty scope remains authenticated',async()=>{
 assert.deepEqual(await restoreBrowserSession(async()=>[]),{state:'authenticated',session:{mode:'browser'},stores:[],denied:false});
});
test('only an unauthorized response proves the session is absent',async()=>{
 assert.deepEqual(await restoreBrowserSession(async()=>{throw new ServiceError(401)}),{state:'signed-out'});
});
test('forbidden retains session without displaying protected Store data',async()=>{
 assert.deepEqual(await restoreBrowserSession(async()=>{throw new ServiceError(403)}),{state:'authenticated',session:{mode:'browser'},stores:[],denied:true});
});
test('service failures and malformed data do not become logout or cached access',async()=>{
 for(const error of [new Error('offline'),new ServiceError(503),new ServiceError(404),new ServiceError(400),new SyntaxError('bad JSON')]){
  assert.deepEqual(await restoreBrowserSession(async()=>{throw error}),{state:'unavailable'});
 }
});
test('retry uses the current API after outage and then revocation',async()=>{
 const original=global.fetch;
 let response;
 const requests=[];
 global.fetch=async request=>{requests.push(request);return response()};
 try{
  const client=merchantClient('http://127.0.0.1:12345','http://127.0.0.1:12345','browser');
  response=()=>{throw new TypeError('offline')};
  assert.deepEqual(await restoreBrowserSession(client.list),{state:'unavailable'});
  response=()=>new Response(JSON.stringify(fixture),{headers:{'Content-Type':'application/json'}});
  assert.deepEqual(await restoreBrowserSession(client.list),{state:'authenticated',session:{mode:'browser'},stores:fixture,denied:false});
  response=()=>new Response('{"code":"unauthorized"}',{status:401,headers:{'Content-Type':'application/json'}});
  assert.deepEqual(await restoreBrowserSession(client.list),{state:'signed-out'});
  assert.equal(requests.length,3);
  for(const r of requests){
   assert.equal(r.credentials,'same-origin');
   assert.equal(r.headers.get('X-Session-Token'),null);
  }
 }finally{global.fetch=original}
});
