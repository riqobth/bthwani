const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {productClient,ServiceError}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
const original=global.fetch;
const origin='http://127.0.0.1:1',scope='a'.repeat(64);
const profile={personId:1,merchantState:'none',captainState:'none',isOperator:false};
const failure=status=>e=>e instanceof ServiceError&&e.status===status;

test('qualification requires a verified account and reads only its scoped progress',async()=>{
 const client=productClient(origin,origin,'browser'),session={mode:'browser'},calls=[];
 global.fetch=async req=>{
  calls.push(req);
  const url=new URL(req.url);
  if(url.pathname==='/me')return Response.json(profile,{headers:{'X-Merchant-Context':scope}});
  assert.equal(url.pathname,'/me/order-qualification');
  assert.equal(req.method,'GET');
  assert.equal(req.headers.get('X-Merchant-Context'),scope);
  return Response.json({verifiedSuccessfulOrderCount:3,requiresReview:true});
 };
 try{
  await assert.rejects(client.orderQualification(session),failure(403));
  assert.equal(calls.length,0);
  await client.me(session);
  assert.deepEqual(await client.orderQualification(session),{verifiedSuccessfulOrderCount:3,requiresReview:true});
  assert.equal(calls.length,2);
 }finally{global.fetch=original}
});
test('qualification rejects malformed evidence and propagates denied sessions',async()=>{
 const client=productClient(origin,origin,'native'),session={mode:'native',token:'synthetic'};
 let response;
 global.fetch=async req=>{
  const url=new URL(req.url);
  assert.equal(req.headers.get('X-Session-Token'),'synthetic');
  if(url.pathname==='/me')return Response.json(profile,{headers:{'X-Merchant-Context':scope}});
  assert.equal(req.headers.get('X-Merchant-Context'),scope);
  return response;
 };
 try{
  await client.me(session);
  for(const value of [null,{}, {verifiedSuccessfulOrderCount:-1,requiresReview:false},
   {verifiedSuccessfulOrderCount:4,requiresReview:false},{verifiedSuccessfulOrderCount:1.5,requiresReview:false},
   {verifiedSuccessfulOrderCount:'3',requiresReview:false},{verifiedSuccessfulOrderCount:3,requiresReview:0},
   {verifiedSuccessfulOrderCount:3,requiresReview:false,private:'unexpected'}]){
   response=Response.json(value);
   await assert.rejects(client.orderQualification(session),failure(503));
  }
  response=Response.json({error:'denied'},{status:403});
  await assert.rejects(client.orderQualification(session),failure(403));
 }finally{global.fetch=original}
});
