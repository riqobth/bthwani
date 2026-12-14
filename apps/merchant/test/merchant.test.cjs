const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {merchantClient,ServiceError}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'merchant.js'));
const native={mode:'native',token:'synthetic-session'};
const browser={mode:'browser'};
const valid={id:7,name:'Synthetic Store'};
const originalFetch=global.fetch;
function fixture(body,status=200){
 let requests=[];
 global.fetch=async request=>{
  requests.push(request);
  return new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}});
 };
 return requests;
}
function client(mode){return merchantClient('http://127.0.0.1:1','http://127.0.0.1:1',mode)}
function rejected(status){return e=>e instanceof ServiceError&&e.status===status}
test('list enforces runtime contract in both session modes',async t=>{
 try{
  for(const s of [native,browser]){
   await t.test(s.mode+' accepts valid response and isolates credentials',async()=>{
    let requests=fixture([valid,{id:Number.MAX_SAFE_INTEGER,name:'Maximum'}]);
    assert.deepEqual(await client(s.mode).list(s),[valid,{id:Number.MAX_SAFE_INTEGER,name:'Maximum'}]);
    assert.equal(requests.length,1);
    assert.equal(requests[0].headers.get('X-Session-Token'),s.mode==='native'?native.token:null);
    assert.equal(requests[0].credentials,s.mode==='native'?'omit':'same-origin');
   });
   await t.test(s.mode+' accepts empty list',async()=>{
    fixture([]);assert.deepEqual(await client(s.mode).list(s),[]);
   });
   for(const [label,value] of [
    ['not array',valid],['null',null],['missing name',[{id:7}]],['zero id',[{id:0,name:'S'}]],
    ['fractional id',[{id:7.5,name:'S'}]],['unsafe id',[{id:Number.MAX_SAFE_INTEGER+1,name:'S'}]],
    ['string id',[{id:'7',name:'S'}]],['empty name',[{id:7,name:''}]],['numeric name',[{id:7,name:4}]],
    ['additional field',[{...valid,private:'not in contract'}]],['duplicate ID',[valid,valid]],
    ['mixed valid and invalid',[valid,null]]
   ]){
    await t.test(s.mode+' rejects '+label,async()=>{
     fixture(value);
     await assert.rejects(client(s.mode).list(s),rejected(503));
    });
   }
   await t.test(s.mode+' preserves API denial status',async()=>{
    fixture({code:'forbidden'},403);await assert.rejects(client(s.mode).list(s),rejected(403));
   });
  }
 }finally{global.fetch=originalFetch}
});
test('detail validates identifier and response association',async t=>{
 try{
  await t.test('matching valid Store',async()=>{fixture(valid);assert.deepEqual(await client('native').detail(native,7),valid)});
  await t.test('wrong Store must not be displayed',async()=>{fixture({...valid,id:8});await assert.rejects(client('native').detail(native,7),rejected(503))});
  await t.test('malformed Store rejected',async()=>{fixture({id:7});await assert.rejects(client('browser').detail(browser,7),rejected(503))});
  await t.test('invalid identifier never contacts API',async()=>{
   let requests=fixture(valid);
   for(const id of [0,-1,1.5,NaN,Infinity,Number.MAX_SAFE_INTEGER+1])await assert.rejects(client('native').detail(native,id),rejected(400));
   assert.equal(requests.length,0);
  });
 }finally{global.fetch=originalFetch}
});
