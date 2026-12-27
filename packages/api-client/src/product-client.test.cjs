const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {productClient:merchantClient,ServiceError,isValidWeeklyHours,isValidServiceAreaIds,validStoreAvailabilityInput,matchesStoreAvailabilityInput}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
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

test('marketplace basket review validates partial evidence and exact totals',async()=>{
 const api=client('browser');
 const offer=(id,storeId,priceMinor,stockQty=5,unit='piece',currency='YER')=>
  ({id,storeId,title:'Item '+id,unit,priceMinor,currency,stockQty});
 const input={items:[1,2,3,4,5,6].map(itemId=>({itemId,quantity:2}))};
 const data={currency:'YER',sourceSubtotalMinor:1200,
  source:input.items.map(({itemId})=>offer(itemId,7,100)),unidentifiedSourceIds:[6],nextAfter:null,
  stores:[{storeId:8,storeName:'Other',matchedSubtotalMinor:160,subtotalMinor:null,items:[
   {sourceItemId:1,status:'matched',offer:offer(11,8,80)},
   {sourceItemId:2,status:'incompatible',offer:offer(12,8,80,5,'box')},
   {sourceItemId:3,status:'insufficient',offer:offer(13,8,80,1)},
   {sourceItemId:4,status:'missing',offer:null},
   {sourceItemId:5,status:'ambiguous',offer:null},
   {sourceItemId:6,status:'unidentified',offer:null}]}]};
 try{
  const calls=fixture(data);
  assert.deepEqual(await api.reviewMarketplaceBasket(7,input),data);
  assert.equal(new URL(calls[0].url).pathname,'/public/stores/7/basket-marketplace-review');
  for(const change of [
   v=>v.stores[0].subtotalMinor=160,
   v=>v.stores[0].matchedSubtotalMinor=0,
   v=>v.stores[0].items[0].offer.storeId=9,
   v=>v.stores[0].items[2].status='matched',
   v=>v.stores[0].items[3].offer=offer(14,8,80),
   v=>v.unidentifiedSourceIds=[],
   v=>v.sourceSubtotalMinor=1201,
   v=>v.nextAfter=8
  ]){
   const invalid=structuredClone(data);change(invalid);fixture(invalid);
   await assert.rejects(api.reviewMarketplaceBasket(7,input),rejected(503));
  }
  const blocked=fixture(data);
  await assert.rejects(api.reviewMarketplaceBasket(7,{items:[input.items[0],input.items[0]]}),rejected(400));
  assert.equal(blocked.length,0);
 }finally{global.fetch=originalFetch}
});
test('revoke other sessions requires and sends the verified account scope',async()=>{
 const api=client('browser'),session={mode:'browser'},scope='a'.repeat(64);
 const calls=[];
 global.fetch=async request=>{
  calls.push(request);
  if(new URL(request.url).pathname==='/stores')return Response.json([],{headers:{'X-Merchant-Context':scope}});
  assert.equal(new URL(request.url).pathname,'/me/sessions/revoke-others');
  assert.equal(request.method,'POST');
  assert.equal(request.headers.get('X-Merchant-Context'),scope);
  return new Response(null,{status:204});
 };
 try{
  await assert.rejects(api.revokeOtherSessions(session),rejected(403));
  assert.equal(calls.length,0);
  await api.list(session);
  await api.revokeOtherSessions(session);
  assert.equal(calls.length,2);
 }finally{global.fetch=originalFetch;}
});
test('bound sessions send their identity scope on reads after a browser account change',async()=>{
 const api=client('browser');
 const session={mode:'browser'};
 const scopeA='a'.repeat(64),scopeB='b'.repeat(64);
 let scope=scopeA;
 const calls=[];
 global.fetch=async request=>{
  calls.push(request);
  const expected=request.headers.get('X-Merchant-Context');
  if(expected&&expected!==scope)return Response.json({code:'forbidden'},{status:403});
  const data=new URL(request.url).pathname==='/stores'?[valid]:valid;
  return Response.json(data,{headers:{'X-Merchant-Context':scope}});
 };
 try{
  await api.list(session);
  assert.deepEqual(await api.detail(session,7),valid);
  assert.equal(calls[1].headers.get('X-Merchant-Context'),scopeA);
  scope=scopeB;
  await assert.rejects(api.detail(session,7),rejected(403));
  await assert.rejects(api.list(session),rejected(403));
  const fresh={mode:'browser'};
  assert.deepEqual(await api.list(fresh),[valid]);
  assert.deepEqual(await api.detail(fresh,7),valid);
  assert.equal(calls.at(-1).headers.get('X-Merchant-Context'),scopeB);
 }finally{global.fetch=originalFetch}
});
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

test('geography mutations validate inputs before sending and bind exact operator identity',async t=>{
 try{
  const requests=fixture({id:12,countryCode:'YE',name:'مدينة تجريبية',active:true,revision:'1'});
  const api=client('browser');
  await assert.rejects(api.createCity(browser,{name:' مدينة ',countryCode:'ye'}),rejected(400));
  assert.equal(requests.length,0);
  assert.deepEqual(await api.createCity(browser,{name:'مدينة تجريبية',countryCode:'YE'}),{id:12,countryCode:'YE',name:'مدينة تجريبية',active:true,revision:'1'});
  assert.equal(requests.length,1);
  assert.equal(new URL(requests[0].url).pathname,'/operator/cities');
  assert.deepEqual(await requests[0].json(),{name:'مدينة تجريبية',countryCode:'YE'});
  assert.equal(requests[0].credentials,'same-origin');
  assert.equal(requests[0].headers.get('X-Session-Token'),null);
 }finally{global.fetch=originalFetch}
});

test('geography response readers reject malformed rows and keep empty arrays',async()=>{
 try{
  fixture([]);let api=client('browser');assert.deepEqual(await api.operatorServiceAreas(browser),[]);
  fixture([{cityId:3,countryCode:'YE',cityName:'صنعاء',cityActive:true,cityRevision:'1',serviceAreaId:null,serviceAreaName:null,serviceAreaActive:null,serviceAreaRevision:null}]);api=client('browser');
  assert.equal((await api.operatorServiceAreas(browser))[0].cityId,3);
  fixture([{cityId:3,countryCode:'YE',cityName:'صنعاء',cityActive:true,cityRevision:'1',serviceAreaId:null,serviceAreaName:null,serviceAreaActive:null,serviceAreaRevision:null,internal:'leak'}]);api=client('browser');
  await assert.rejects(api.operatorServiceAreas(browser),rejected(503));
  fixture([{cityId:3,countryCode:'YE',cityName:'',cityActive:true,cityRevision:'1',serviceAreaId:null,serviceAreaName:null,serviceAreaActive:null,serviceAreaRevision:null}]);api=client('browser');
  await assert.rejects(api.operatorServiceAreas(browser),rejected(503));
  fixture([{cityId:3,countryCode:'YE',cityName:'صنعاء',serviceAreaId:7,serviceAreaName:'حي تجريبي'}]);api=client('browser');
  assert.equal((await api.listActiveServiceAreas())[0].serviceAreaId,7);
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
test('session transport rejects wrong mode and invalid credentials before network',async()=>{
 try{
  const requests=fixture([]);
  for(const [mode,s] of [
   ['native',browser],['browser',native],
   ...['','x y','a,b','x\nz','x'.repeat(4097)].map(token=>['native',{mode:'native',token}])
  ]){
   const c=client(mode);
   await assert.rejects(c.list(s),rejected(401));
   await assert.rejects(c.detail(s,7),rejected(401));
   await assert.rejects(c.logout(s),rejected(401));
  }
  assert.equal(requests.length,0);
 }finally{global.fetch=originalFetch}
});
test('browser logout is bound, never replayed and reads back uncertain results',async()=>{
 const scope='a'.repeat(64);
 try{
  for(const outcome of ['success','lost','switched','unknown']){
   const api=client('browser'), session={mode:'browser'};
   global.fetch=async()=>Response.json([],{headers:{'X-Merchant-Context':scope}});
   await api.list(session);
   const seen=[];
   global.fetch=async request=>{
    const path=new URL(request.url).pathname;
    seen.push(path);
    assert.equal(request.headers.get('X-Merchant-Context'),scope);
    if(path==='/me/logout'){
     if(outcome==='lost')throw new TypeError('lost response');
     return new Response(null,{status:outcome==='success'?204:503});
    }
    assert.equal(path,'/me');
    return new Response(null,{status:outcome==='lost'?401:outcome==='switched'?403:503});
   };
   if(outcome==='success'||outcome==='lost')await api.logout(session);
   else await assert.rejects(api.logout(session),rejected(outcome==='switched'?403:503));
   assert.deepEqual(seen,outcome==='success'?['/me/logout']:['/me/logout','/me']);
  }
  const calls=fixture({});
  await assert.rejects(client('browser').logout({mode:'browser'}),rejected(403));
  assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch}
});
test('authorized API requests disallow automatic redirects',async()=>{
 try{
  for(const s of [native,browser]){
   let requests=fixture([valid]);await client(s.mode).list(s);
   assert.equal(requests[0].redirect,'error');
   requests=fixture(valid);await client(s.mode).detail(s,7);
   assert.equal(requests[0].redirect,'error');
  }
 }finally{global.fetch=originalFetch}
});
test('native logout never follows an automatic redirect with a session token',async()=>{
 try{
  let requests=[];
  global.fetch=async(url,init)=>{requests.push({url,init});return new Response(null,{status:204})};
  await client('native').logout(native);
  assert.equal(requests.length,1);
  assert.equal(requests[0].init.redirect,'error');
  assert.equal(requests[0].init.credentials,'omit');
  assert.equal(requests[0].init.method,'DELETE');
 }finally{global.fetch=originalFetch}
});
test('login refuses invalid provider token and does not follow flow redirects',async()=>{
 try{
  const calls=[];
  global.fetch=async(url,init)=>{
   calls.push({url,init});
   return new Response(JSON.stringify(calls.length===1?{id:'fixture-flow'}:{session_token:'invalid token'}),{status:200,headers:{'Content-Type':'application/json'}});
  };
  await assert.rejects(client('native').login('synthetic@example.invalid','fixture'),rejected(503));
  assert.equal(calls[0].init.redirect,'error');
  assert.equal(calls[1].init.redirect,'manual');
 }finally{global.fetch=originalFetch}
});
test('service configuration refuses insecure or ambiguous remote origins before fetch',()=>{
 const requests=fixture([]);
 try{
  const local='http://127.0.0.1:12345';
  for(const value of [
   'http://example.invalid:12345','http://192.0.2.1:12345','http://localhost:12345',
  'http://a.b.localhost:12345','http://-bad.localhost:12345',
   'http://127.0.0.1','http://127.0.0.2:12345','http://127.1:12345','http://127.0.0.1:0',
   'ftp://127.0.0.1:12345','https://user:pass@example.invalid','https://example.invalid/path',
   'https://example.invalid?','https://example.invalid#','https://example.invalid?x=1',
   ' https://example.invalid','not a URL'
  ]){
   assert.throws(()=>merchantClient(value,local,'native'),rejected(400),value);
   assert.throws(()=>merchantClient(local,value,'native'),rejected(400),value);
  }
  assert.throws(()=>merchantClient(local,'http://127.0.0.1:12346','browser'),rejected(400));
  assert.equal(requests.length,0);
 }finally{global.fetch=originalFetch}
});
test('canonical local and HTTPS service origins are supported',async()=>{
 try{
  for(const [api,identity,mode] of [
   ['http://127.0.0.1:12345/','http://127.0.0.1:12346','native'],
   ['https://api.example.invalid','https://identity.example.invalid/','native'],
   ['https://merchant.example.invalid','https://merchant.example.invalid/','browser'],
   ['http://merchant.localhost:60279','http://merchant.localhost:60279/','browser']
  ]){
   const requests=fixture([valid]);
   const session=mode==='native'?native:browser;
   assert.deepEqual(await merchantClient(api,identity,mode).list(session),[valid]);
   assert.equal(requests[0].url,new URL('/stores',api).href);
  }
 }finally{global.fetch=originalFetch}
});
test('real loopback HTTP request never follows a redirect with native credentials',async()=>{
 const http=require('node:http');
 const {once}=require('node:events');
 const seen=[];
 const server=http.createServer((req,res)=>{
  seen.push({path:req.url,token:req.headers['x-session-token']});
  if(req.url==='/stores'){res.writeHead(302,{Location:'/unexpected'});res.end();}
  else{res.writeHead(200,{'Content-Type':'application/json'});res.end('[]');}
 });
 server.listen(0,'127.0.0.1');
 await once(server,'listening');
 try{
  const origin='http://127.0.0.1:'+server.address().port;
  await assert.rejects(merchantClient(origin,origin,'native').list(native));
  assert.deepEqual(seen,[{path:'/stores',token:native.token}]);
 }finally{
  await new Promise((resolve,reject)=>server.close(err=>err?reject(err):resolve()));
 }
});
test('stalled identity and Store requests abort at the operation deadline',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});
 try{
  for(const run of [c=>c.login('a','b'),c=>c.list(native),c=>c.detail(native,7),c=>c.logout(native)]){
   let signal;
   global.fetch=(request,init)=>new Promise((_,reject)=>{
    signal=init?.signal??request.signal;
    signal.addEventListener('abort',()=>reject(signal.reason),{once:true});
   });
   const pending=assert.rejects(run(client('native')),rejected(503));
   await Promise.resolve();
   assert.equal(signal.aborted,false);
   t.mock.timers.tick(10000);
   assert.equal(signal.aborted,true);
   await pending;
  }
 }finally{global.fetch=originalFetch;t.mock.timers.reset()}
});
test('draft retry preserves intent and rejects an unrelated response',async()=>{
 const body={requestId:'f77e052c-af64-4a96-a09a-2263e0e2fff1',name:valid.name};
 try{
  const requests=fixture(valid);
  const c=client('browser');
  for(let i=0;i<2;i++)assert.deepEqual(await c.createDraft(browser,body),valid);
  for(const request of requests){
   assert.equal(request.method,'POST');
   assert.equal(request.credentials,'same-origin');
   assert.equal(request.redirect,'error');
   assert.deepEqual(await request.json(),body);
  }
  fixture({...valid,name:'other'});
  await assert.rejects(client('native').createDraft(native,body),rejected(503));
  fixture({},409);
  await assert.rejects(client('native').createDraft(native,body),rejected(409));
 }finally{global.fetch=originalFetch}
});
test('profile validation and revision conflicts protect drafts',async()=>{
 const profile={categoryId:4,name:'متجر',city:'عدن',activity:'مخبز',address:'شارع',revision:'1',stage:'draft'};
 try{
  for(const invalid of [{revision:'01'},{stage:'unknown'},{stage:'submitted',address:''},{stage:'published',address:''},{name:'�'},{owner:3}]){
   fixture({...profile,...invalid});
   await assert.rejects(client('native').profile(native,7),rejected(503));
  }
  const legacy={...profile,name:'\uFEFFStore'};
  fixture(legacy);
  assert.deepEqual(await client('native').profile(native,7),legacy);
  const published={...profile,stage:'published'};
  fixture(published);
  assert.deepEqual(await client('native').profile(native,7),published);
  fixture(profile);
  await assert.rejects(client('browser').saveProfile(browser,7,profile),rejected(503));
  fixture({},409);
  await assert.rejects(client('browser').saveProfile(browser,7,profile),rejected(409));
  const requests=fixture({...profile,revision:'2'});
  assert.equal((await client('browser').saveProfile(browser,7,profile)).revision,'2');
  assert.equal(requests[0].method,'PUT');
  await assert.rejects(client('browser').createDraft(browser,{name:'�',requestId:'bad'}),rejected(400));
  assert.equal(requests.length,1);
 }finally{global.fetch=originalFetch}
});
test('catalog items validate contract, inputs, retries, and conflicts',async()=>{
 const item={id:11,storeId:7,title:'خبز بر',unit:'رغيف',priceMinor:250,currency:'YER',stockQty:10,available:true,revision:'1'};
 const createBody={requestId:'123e4567-e89b-42d3-a456-426614174000',title:item.title,unit:item.unit,priceMinor:item.priceMinor,currency:item.currency,stockQty:item.stockQty,available:item.available};
 const updateBody={title:'خبز أبيض',unit:'ربطة',priceMinor:500,currency:'YER',stockQty:0,available:false,revision:'1'};
 try{
  fixture([item]);
  assert.deepEqual(await client('native').items(native,7),[item]);
  fixture([{...item,storeId:8}]);
  await assert.rejects(client('native').items(native,7),rejected(503));
  for(const bad of [{priceMinor:1.5},{stockQty:-1},{currency:'yer'},{available:'yes'},{extra:1}]){
   fixture([{...item,...bad}]);
   await assert.rejects(client('native').items(native,7),rejected(503));
  }
  fixture({...item,...updateBody,revision:'1'});
  await assert.rejects(client('browser').updateItem(browser,7,11,updateBody),rejected(503));
  fixture({},409);
  await assert.rejects(client('browser').updateItem(browser,7,11,updateBody),rejected(409));
  const updated={...item,...updateBody,revision:'2'};
  const updateReqs=fixture(updated);
  assert.deepEqual(await client('browser').updateItem(browser,7,11,updateBody),updated);
  assert.equal(updateReqs[0].method,'PUT');
 }finally{global.fetch=originalFetch}
});
test('store orders and merchant wallets validate contract and actions',async()=>{
 const order={id:5,storeId:7,status:'pending',currency:'YER',totalMinor:500,revision:'1',items:[{itemId:11,title:'خبز بر',unit:'رغيف',unitPriceMinor:250,quantity:2,lineTotalMinor:500}]};
 try{
  fixture([order]);
  assert.deepEqual(await client('native').storeOrders(native,7),[order]);
  fixture([{...order,storeId:8}]);
  await assert.rejects(client('native').storeOrders(native,7),rejected(503));
  fixture([{...order,status:'bad'}]);
  await assert.rejects(client('native').storeOrders(native,7),rejected(503));
  const assigned={...order,status:'ready',revision:'5',deliveryStatus:'assigned'};
  fixture([assigned]);
  assert.deepEqual(await client('native').storeOrders(native,7),[assigned]);
  const withdrawn={...assigned,deliveryStatus:'withdrawn'};
  fixture([withdrawn]);
  assert.deepEqual(await client('native').storeOrders(native,7),[withdrawn]);
  fixture([{...withdrawn,status:'completed'}]);
  await assert.rejects(client('native').storeOrders(native,7),rejected(503));
  fixture([{...assigned,deliveryStatus:'delivered'}]);
  await assert.rejects(client('native').storeOrders(native,7),rejected(503));
  const authorized={...assigned,revision:'6',deliveryStatus:'authorized'};
  fixture(authorized);
  assert.deepEqual(await client('browser').transitionStoreOrder(browser,7,5,{action:'authorize',revision:'5'}),authorized);
  const accepted={...order,status:'accepted',revision:'2'};
  fixture(accepted);
  assert.deepEqual(await client('browser').transitionStoreOrder(browser,7,5,{action:'accept',revision:'1'}),accepted);
  const replaced={...accepted,revision:'3'};
  const replacementRequests=fixture(replaced);
  assert.deepEqual(await client('browser').transitionStoreOrder(browser,7,5,{action:'replace_expired_lots',revision:'2'}),replaced);
  assert.deepEqual(await replacementRequests[0].clone().json(),{action:'replace_expired_lots',revision:'2'});
  await assert.rejects(client('browser').transitionStoreOrder(browser,7,5,{action:'invalid',revision:'1'}),rejected(400));
  const wallets=[{accountId:1,currency:'YER',balanceMinor:428}];
  fixture(wallets);
  assert.deepEqual(await client('native').merchantWallets(native),wallets);
  fixture([{accountId:1,currency:'YER',balanceMinor:-1}]);
  await assert.rejects(client('native').merchantWallets(native),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('delivery reads validate custody and receipts stay scoped to the signed-in actor',async()=>{
 const s={mode:'browser'};
 const task={orderId:9,storeId:7,stage:'picked_up',revision:'11',handoffCode:'0abdc987'};
 try{
  fixture([task]);
  assert.deepEqual(await client('browser').captainTasks(s),[task]);
  for(const invalid of [[task,task],[{...task,stage:'offered'}],[{...task,handoffCode:null}],[{...task,stage:'other'}]]){
   fixture(invalid);
   await assert.rejects(client('browser').captainTasks(s),rejected(503));
  }
  const offer={orderId:9,storeId:7,stage:'offered',revision:'4',offerSeconds:60};
  fixture([offer]);
  assert.deepEqual(await client('browser').captainTasks(s),[offer]);
  const area={serviceAreaId:3,cityName:'صنعاء',serviceAreaName:'السبعين'};
  const destination={...area,address:'شارع الستين',recipientName:'عميل'};
  const offeredWithArea={...offer,deliveryArea:area,deliverySource:'bthwani'};
  fixture([offeredWithArea]);
  assert.deepEqual(await client('browser').captainTasks(s),[offeredWithArea]);
  const assignedWithDest={orderId:9,storeId:7,stage:'assigned',revision:'5',deliveryDestination:destination};
  fixture([assignedWithDest]);
  assert.deepEqual(await client('browser').captainTasks(s),[assignedWithDest]);
  const pickupLocation={name:'Store',city:'Aden',address:'Main Street'};
  fixture([{...assignedWithDest,pickupLocation}]);
  assert.deepEqual(await client('browser').captainTasks(s),[{...assignedWithDest,pickupLocation}]);
  const pickedWithDest={...task,deliveryDestination:destination,deliverySource:'store'};
  fixture([pickedWithDest]);
  assert.deepEqual(await client('browser').captainTasks(s),[pickedWithDest]);
  for(const invalid of [
   {...offer,pickupLocation},
   {...task,pickupLocation},
   {...assignedWithDest,pickupLocation:{...pickupLocation,address:''}},
   {...assignedWithDest,pickupLocation:{...pickupLocation,extra:'x'}},
   {...offer,deliverySource:'other'},
   {...offer,deliverySource:null},
   {...offer,deliverySource:'store',handoffCode:'0abdc987'},
   {...offer,offerSeconds:0},
   {...offer,offerSeconds:undefined},
   {...offer,stage:'expired'},
   {...offer,stage:'assigned'},
   {...offer,deliveryDestination:destination},
   {...offer,deliveryArea:{...area,cityName:''}},
   {...offer,deliveryArea:{...area,extra:'x'}},
   {...assignedWithDest,deliveryArea:area},
   {...pickedWithDest,deliveryArea:area}
  ]){
   fixture([invalid]);
   await assert.rejects(client('browser').captainTasks(s),rejected(503));
  }
  const body={action:'receive',revision:'11',handoffCode:task.handoffCode};
  const requests=fixture({revision:'12'});
  assert.equal(await client('browser').delivery(s,9,body),'12');
  assert.deepEqual(await requests[0].json(),body);
  assert.equal(new URL(requests[0].url).pathname,'/orders/9/delivery');
  await assert.rejects(client('browser').delivery(s,9,{...body,action:'pickup'}),rejected(400));
  await assert.rejects(client('browser').delivery(s,9,{...body,handoffCode:'bad'}),rejected(400));
  fixture({revision:'13'});
  await assert.rejects(client('browser').delivery(s,9,body),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('reviewed checkout binds the actor and checks the reservation and hold receipts',async()=>{
 const expected={title:'Bread',unit:'loaf',priceMinor:300,currency:'YER'};
 const body={requestId:'c1111111-1111-4111-8111-111111111111',storeId:7,items:[{itemId:2,quantity:2,expected}]};
 const line={itemId:2,title:'Bread',unit:'loaf',unitPriceMinor:300,quantity:2,lineTotalMinor:600};
 const order={id:8,storeId:7,revision:'1',status:'pending',paymentStatus:'unpaid',currency:'YER',totalMinor:600,items:[line]};
 const hold={entryId:1,referenceId:8,referenceType:'order_hold',currency:'YER',amountMinor:600};
 let result=[];
 const scope='a'.repeat(64);
 try{
  global.fetch=async request=>{
   if(request.method==='POST')assert.equal(request.headers.get('X-Merchant-Context'),scope);
   return Response.json(result,{headers:{'X-Merchant-Context':scope}});
  };
  const api=client('browser');
  await assert.rejects(api.checkout(browser,body),rejected(400));
  await api.list(browser);
  result=order;
  assert.deepEqual(await api.checkout(browser,body),order);
  for(result of [{...order,storeId:8},{...order,totalMinor:601},{...order,items:[{...line,unit:'kg'}]},{...order,paymentStatus:'unknown'}]){
   await assert.rejects(api.checkout(browser,body),rejected(503));
  }
  result=hold;
  await api.pay(browser,order,body.requestId);
  for(result of [{...hold,referenceId:9},{...hold,referenceType:'order_release'},{...hold,amountMinor:601}]){
   await assert.rejects(api.pay(browser,order,body.requestId),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('order receipt reads one authenticated order and fails closed on mismatched identity',async()=>{
 const order={id:8,storeId:7,revision:'1',status:'pending',paymentStatus:'unpaid',currency:'YER',totalMinor:600,items:[{itemId:2,title:'Bread',unit:'loaf',unitPriceMinor:300,quantity:2,lineTotalMinor:600}]};
 const scope='b'.repeat(64);
 let result=order,status=200,calls=0;
 try{
  global.fetch=async request=>{
   const path=new URL(request.url).pathname;
   if(path==='/stores')return Response.json([],{headers:{'X-Merchant-Context':scope}});
   assert.equal(path,'/orders/8');
   assert.equal(request.method,'GET');
   assert.equal(request.headers.get('X-Merchant-Context'),scope);
   assert.equal(request.headers.get('X-BTHWANI-Order-Payment'),'cash-coverage-v1');
   calls++;
   return Response.json(result,{status});
  };
  const api=client('browser');
  await assert.rejects(api.customerOrderByID(browser,8),rejected(400));
  await api.list(browser);
  for(const id of [0,8.1,Number.MAX_SAFE_INTEGER+1])await assert.rejects(api.customerOrderByID(browser,id),rejected(400));
  assert.equal(calls,0);
  assert.deepEqual(await api.customerOrderByID(browser,8),order);
  status=404;assert.equal(await api.customerOrderByID(browser,8),null);
  for(const code of [401,403,503]){
   status=code;await assert.rejects(api.customerOrderByID(browser,8),rejected(code));
  }
  status=200;
  result={...order,id:9};await assert.rejects(api.customerOrderByID(browser,8),rejected(503));
  result={...order,paymentStatus:'invented'};await assert.rejects(api.customerOrderByID(browser,8),rejected(503));
  for(const paymentStatus of ['cash_collected','cash_handed_over']){
   result={...order,status:'completed',paymentStatus};
   assert.deepEqual(await api.customerOrderByID(browser,8),result);
   result={...order,paymentStatus};
   await assert.rejects(api.customerOrderByID(browser,8),rejected(503));
   result={...order,status:'completed',paymentStatus,handoverMethod:'pickup'};
   await assert.rejects(api.customerOrderByID(browser,8),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('operator account reconciliation preserves exact amounts and rejects false matches',async()=>{
 const result={accountId:7,currency:'YER',recordedMinor:'1',postedMinor:'18014398509481982',
  differenceMinor:'-18014398509481981',currencyMismatchCount:'0',status:'balance_mismatch'};
 let body=result;
 try{
  global.fetch=async request=>{
   assert.equal(new URL(request.url).pathname,'/operator/ledger/accounts/7/reconciliation');
   assert.equal(request.method,'GET');
   return Response.json(body);
  };
  const api=client('browser');
  assert.deepEqual(await api.operatorLedgerAccountReconciliation(browser,7),result);
  for(body of [{...result,status:'matched'},{...result,accountId:8},{...result,postedMinor:'01'},
    {...result,currencyMismatchCount:'-1'},{...result,differenceMinor:'0'}]){
   await assert.rejects(api.operatorLedgerAccountReconciliation(browser,7),rejected(503));
  }
  body={...result,currencyMismatchCount:'1',status:'currency_mismatch'};
  assert.deepEqual(await api.operatorLedgerAccountReconciliation(browser,7),body);
  await assert.rejects(api.operatorLedgerAccountReconciliation(browser,0),rejected(400));
 }finally{global.fetch=originalFetch}
});

test('cash availability validates public scope and cash due requires platform delivery',async()=>{
 let result={storeId:7,currency:'YER',cashAvailable:true};
 try{
  global.fetch=async request=>{
   const u=new URL(request.url);
   assert.equal(u.pathname,'/public/stores/7/checkout-cash-availability');
   assert.equal(u.searchParams.get('currency'),'YER');
   return Response.json(result);
  };
  const api=client('browser');
  assert.equal(await api.checkoutCashAvailability(7,'YER'),true);
  for(const bad of [{storeId:8,currency:'YER',cashAvailable:true},{storeId:7,currency:'USD',cashAvailable:true},{storeId:7,currency:'YER',cashAvailable:'true'}]){
   result=bad;await assert.rejects(api.checkoutCashAvailability(7,'YER'),rejected(503));
  }
  await assert.rejects(api.checkoutCashAvailability(7,'yer'),rejected(400));
 }finally{global.fetch=originalFetch}
});

test('checkout receipt reconciles the exact original command without a write',async()=>{
 const body={requestId:'c1111111-1111-4111-8111-111111111111',storeId:7,items:[{itemId:2,quantity:2,expected:{title:'Bread',unit:'loaf',priceMinor:300,currency:'YER'}}]};
 const line={itemId:2,title:'Bread',unit:'loaf',unitPriceMinor:300,quantity:2,lineTotalMinor:600};
 const order={id:8,storeId:7,revision:'2',status:'cancelled',paymentStatus:'unpaid',currency:'YER',totalMinor:600,items:[line]};
 const receipt={requestId:body.requestId,order};
 const scope='a'.repeat(64);
 let result=receipt,status=200,calls=0;
 try{
  global.fetch=async request=>{
   if(new URL(request.url).pathname==='/stores')return Response.json([],{headers:{'X-Merchant-Context':scope}});
   assert.equal(request.method,'GET');
   assert.equal(request.headers.get('X-Merchant-Context'),scope);
   assert.equal(new URL(request.url).pathname,'/orders/requests/'+body.requestId);
   calls++;
   return Response.json(result,{status});
  };
  const api=client('browser');
  await assert.rejects(api.checkoutReceipt(browser,body),rejected(400));
  await api.list(browser);
  await assert.rejects(api.checkoutReceipt(browser,{...body,requestId:'bad'}),rejected(400));
  assert.equal(calls,0);
  assert.deepEqual(await api.checkoutReceipt(browser,body),order);
  status=404;assert.equal(await api.checkoutReceipt(browser,body),null);
  for(const code of [401,403,409,503]){
   status=code;await assert.rejects(api.checkoutReceipt(browser,body),rejected(code));
  }
  status=200;
  for(result of [{...receipt,requestId:'other'},{...receipt,extra:true},{...receipt,order:{...order,storeId:9}},{...receipt,order:{...order,items:[{...line,unit:'kg'}]}},null]){
   await assert.rejects(api.checkoutReceipt(browser,body),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('durable reviewed attempt is owner-bound, immutable, canonical and explicitly closed',async()=>{
 const expected={title:'Bread',unit:'loaf',priceMinor:0,currency:'YER'};
 const id='c1111111-1111-4111-8111-111111111111';
 const body={requestId:id,storeId:7,items:[{itemId:1,quantity:1,expected},{itemId:2,quantity:2,expected}]};
 const scope='a'.repeat(64);
 let status=200,result=body,requests=[];
 try{
  global.fetch=async request=>{
   if(new URL(request.url).pathname==='/stores')return Response.json([],{headers:{'X-Merchant-Context':scope}});
   assert.equal(request.headers.get('X-Merchant-Context'),scope);
   const target=new URL(request.url);
   const p=target.pathname;
   if(request.method==='GET'&&p==='/orders/checkout-attempt')assert.equal(target.searchParams.get('includeHandover'),'true');
   requests.push({method:request.method,p,body:request.method==='PUT'?await request.json():null});
   return Response.json(result,{status});
  };
  const api=client('browser');
  await assert.rejects(api.activeCheckoutAttempt(browser),rejected(400));
  await api.list(browser);
  assert.deepEqual(await api.saveCheckoutAttempt(browser,{...body,items:[...body.items].reverse()}),body);
  assert.deepEqual(requests[0],{method:'PUT',p:'/orders/checkout-attempt',body});
  assert.deepEqual(await api.activeCheckoutAttempt(browser),body);
  status=404;assert.equal(await api.activeCheckoutAttempt(browser),null);
  status=503;await assert.rejects(api.activeCheckoutAttempt(browser),rejected(503));
  status=200;
  const prior=requests.length;
  for(const bad of [{...body,items:[]},{...body,items:[body.items[0],body.items[0]]},{...body,items:[{...body.items[0],quantity:0}]},{...body,items:[{...body.items[0],expected:{...expected,priceMinor:9007199254740991},quantity:2}]},{...body,items:[{...body.items[0],expected:undefined}]}]){
   await assert.rejects(api.saveCheckoutAttempt(browser,bad),rejected(400));
  }
  assert.equal(requests.length,prior);
  result={...body,storeId:8};await assert.rejects(api.saveCheckoutAttempt(browser,body),rejected(503));
  result={...body,items:[{...body.items[0],quantity:1.1}]};await assert.rejects(api.activeCheckoutAttempt(browser),rejected(503));
  result={requestId:id};await api.closeCheckoutAttempt(browser,id);
  assert.deepEqual(requests.at(-1),{method:'POST',p:'/orders/checkout-attempt/'+id+'/close',body:null});
  result={requestId:'other'};await assert.rejects(api.closeCheckoutAttempt(browser,id),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('Captain availability checks window bounds and revision acknowledgement',async()=>{
 const window={remainingSeconds:0,revision:'8'};
 try{
  fixture(window);
  assert.deepEqual(await client('native').availability(native),window);
  for(const bad of [{...window,remainingSeconds:-1},{...window,remainingSeconds:1.5},{...window,revision:'08'},{...window,personId:7}]){
   fixture(bad);
   await assert.rejects(client('native').availability(native),rejected(503));
  }
  const scope='b'.repeat(64);
  let revision='9';
  global.fetch=async request=>{
   if(request.method==='GET')return Response.json([],{headers:{'X-Merchant-Context':scope}});
   assert.equal(request.method,'PUT');
   assert.equal(request.headers.get('X-Merchant-Context'),scope);
   assert.deepEqual(await request.json(),{minutes:0,revision:'8'});
   return Response.json({revision});
  };
  const api=client('native');
  await api.list(native);
  await api.setAvailability(native,{minutes:0,revision:'8'});
  revision='10';
  await assert.rejects(api.setAvailability(native,{minutes:0,revision:'8'}),rejected(503));
  await assert.rejects(api.setAvailability(native,{minutes:1441,revision:'8'}),rejected(400));
 }finally{global.fetch=originalFetch}
});

test('Operator published directory accepts only unique published Stores',async()=>{
 const published={categoryId:4,id:12,name:'متجر',city:'عدن',address:'شارع',activity:'بقالة',stage:'published',revision:'3',reviewNote:''};
 try{
  const requests=fixture([published]);
  assert.deepEqual(await client('browser').operatorPublishedStores(browser),[published]);
  assert.equal(new URL(requests[0].url).pathname,'/operator/published-stores');
  for(const bad of [[published,published],[{...published,stage:'submitted'}],[{...published,stage:'draft'}]]){
   fixture(bad);
   await assert.rejects(client('browser').operatorPublishedStores(browser),rejected(503));
  }
  fixture({},403);
  await assert.rejects(client('browser').operatorPublishedStores(browser),rejected(403));
 }finally{global.fetch=originalFetch}
});

test('operator store submission queue, review decisions, and wallet credits enforce contracts',async()=>{
 const submission={categoryId:4,id:12,name:'متجر التفاؤل',city:'صنعاء',address:'شارع حدة',activity:'بقالة',stage:'submitted',revision:'2',reviewNote:''};
 const published={...submission,stage:'published',revision:'3'};
 const returned={...submission,stage:'draft',revision:'3',reviewNote:'يرجى توضيح العنوان'};
 const topupInput={provider:'synthetic-a',reference:'e1111111-1111-4111-8111-111111111111'};
 const topupReceipt={...topupInput,personId:5,currency:'YER',grossMinor:250,feeMinor:10,netMinor:240,status:'confirmed',entryId:42};
 try{
  const listReqs=fixture([submission]);
  assert.deepEqual(await client('browser').storeSubmissions(browser),[submission]);
  assert.equal(listReqs[0].credentials,'same-origin');
  for(const bad of [[submission,submission],[{...submission,stage:'unknown'}],[{...submission,city:''}],[{...submission,extra:1}]]){
   fixture(bad);
   await assert.rejects(client('browser').storeSubmissions(browser),rejected(503));
  }
  fixture({code:'forbidden'},403);
  await assert.rejects(client('browser').storeSubmissions(browser),rejected(403));

  const badRequests=fixture([]);
  await assert.rejects(client('browser').decideStoreSubmission(browser,12,{decision:'return_to_draft',revision:'2',note:''}),rejected(400));
  await assert.rejects(client('browser').decideStoreSubmission(browser,12,{decision:'return_to_draft',revision:'2',note:'   '}),rejected(400));
  await assert.rejects(client('browser').decideStoreSubmission(browser,0,{decision:'publish',revision:'2',note:''}),rejected(400));
  await assert.rejects(client('browser').reconcileSyntheticTopup(browser,{...topupInput,reference:'00000000-0000-0000-0000-000000000000'}),rejected(400));
  await assert.rejects(client('browser').reconcileSyntheticTopup(browser,{...topupInput,provider:'other'}),rejected(400));
  await assert.rejects(client('browser').customerSyntheticTopup(browser,'synthetic-a','bad'),rejected(400));
  assert.equal(badRequests.length,0);

  fixture(published);
  assert.deepEqual(await client('browser').decideStoreSubmission(browser,12,{decision:'publish',revision:'2',note:''}),published);
  fixture(returned);
  assert.deepEqual(await client('browser').decideStoreSubmission(browser,12,{decision:'return_to_draft',revision:'2',note:'يرجى توضيح العنوان'}),returned);
  fixture(submission);
  await assert.rejects(client('browser').decideStoreSubmission(browser,12,{decision:'publish',revision:'2',note:''}),rejected(503));
  fixture({code:'conflict'},409);
  await assert.rejects(client('browser').decideStoreSubmission(browser,12,{decision:'publish',revision:'2',note:''}),rejected(409));

  const topupReqs=fixture(topupReceipt);
  assert.deepEqual(await client('browser').reconcileSyntheticTopup(browser,topupInput),topupReceipt);
  assert.equal(topupReqs[0].method,'POST');
  assert.deepEqual(await topupReqs[0].json(),topupInput);
  fixture(topupReceipt);
  assert.deepEqual(await client('browser').customerSyntheticTopup(browser,topupInput.provider,topupInput.reference),topupReceipt);
  for(const status of ['pending','failed']){
   const receipt={...topupReceipt,status,entryId:null}; fixture(receipt);
   assert.deepEqual(await client('browser').reconcileSyntheticTopup(browser,topupInput),receipt);
  }
  for(const bad of [{...topupReceipt,provider:'synthetic-b'},{...topupReceipt,netMinor:241},{...topupReceipt,entryId:null},{...topupReceipt,status:'pending'},{...topupReceipt,extra:1}]){
   fixture(bad);
   await assert.rejects(client('browser').reconcileSyntheticTopup(browser,topupInput),rejected(503));
  }
  fixture({code:'conflict'},409);
  await assert.rejects(client('browser').reconcileSyntheticTopup(browser,topupInput),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('operator merchant and captain admission endpoints enforce contracts',async()=>{
 const merchant={id:1001,personId:5,state:'active'};
 const captain={personId:6,active:true};
 try{
  fixture([merchant]);
  assert.deepEqual(await client('browser').operatorMerchants(browser),[merchant]);
  for(const bad of [[merchant,merchant],[{...merchant,state:'bad'}],[{...merchant,personId:0}],[{...merchant,extra:1}]]){
   fixture(bad);
   await assert.rejects(client('browser').operatorMerchants(browser),rejected(503));
  }

  fixture([captain]);
  assert.deepEqual(await client('browser').operatorCaptains(browser),[captain]);
  for(const bad of [[captain,captain],[{...captain,active:'yes'}],[{...captain,personId:0}]]){
   fixture(bad);
   await assert.rejects(client('browser').operatorCaptains(browser),rejected(503));
  }

  const badReqs=fixture([]);
  await assert.rejects(client('browser').setMerchantState(browser,0,{state:'active'}),rejected(400));
  await assert.rejects(client('browser').setMerchantState(browser,5,{state:'deleted'}),rejected(400));
  await assert.rejects(client('browser').setCaptainState(browser,0,{active:true}),rejected(400));
  await assert.rejects(client('browser').setCaptainState(browser,6,{active:'yes'}),rejected(400));
  assert.equal(badReqs.length,0);

  const mReqs=fixture(merchant);
  assert.deepEqual(await client('browser').setMerchantState(browser,5,{state:'active'}),merchant);
  assert.equal(mReqs[0].method,'PUT');
  fixture({...merchant,personId:9});
  await assert.rejects(client('browser').setMerchantState(browser,5,{state:'active'}),rejected(503));
  fixture({...merchant,state:'suspended'});
  await assert.rejects(client('browser').setMerchantState(browser,5,{state:'active'}),rejected(503));
  fixture({code:'not_found'},404);
  await assert.rejects(client('browser').setMerchantState(browser,5,{state:'active'}),rejected(404));

  const cReqs=fixture(captain);
  assert.deepEqual(await client('browser').setCaptainState(browser,6,{active:true}),captain);
  assert.equal(cReqs[0].method,'PUT');
  fixture({...captain,active:false});
  await assert.rejects(client('browser').setCaptainState(browser,6,{active:true}),rejected(503));
  fixture({code:'forbidden'},403);
  await assert.rejects(client('browser').setCaptainState(browser,6,{active:true}),rejected(403));
 }finally{global.fetch=originalFetch}
});

test('store captain memberships validate contracts, inputs, and status propagation',async()=>{
 const captain={personId:8,active:true,captainActive:true};
 try{
  fixture([captain]);
  assert.deepEqual(await client('browser').storeCaptains(browser,7),[captain]);
  for(const bad of [[captain,captain],[{...captain,captainActive:'yes'}],[{...captain,personId:0}],[{...captain,extra:1}]]){
   fixture(bad);
   await assert.rejects(client('browser').storeCaptains(browser,7),rejected(503));
  }

  const badReqs=fixture([]);
  await assert.rejects(client('browser').storeCaptains(browser,0),rejected(400));
  await assert.rejects(client('browser').setStoreCaptain(browser,0,8,{active:true}),rejected(400));
  await assert.rejects(client('browser').setStoreCaptain(browser,7,0,{active:true}),rejected(400));
  await assert.rejects(client('browser').setStoreCaptain(browser,7,8,{active:'yes'}),rejected(400));
  assert.equal(badReqs.length,0);

  const reqs=fixture(captain);
  assert.deepEqual(await client('browser').setStoreCaptain(browser,7,8,{active:true}),captain);
  assert.equal(reqs[0].method,'PUT');
  fixture({...captain,personId:9});
  await assert.rejects(client('browser').setStoreCaptain(browser,7,8,{active:true}),rejected(503));
  fixture({...captain,active:false});
  await assert.rejects(client('browser').setStoreCaptain(browser,7,8,{active:true}),rejected(503));
  fixture({code:'conflict'},409);
  await assert.rejects(client('browser').setStoreCaptain(browser,7,8,{active:true}),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('operator ledger accounts and entries validate contracts and balances',async()=>{
 const clearing={id:1,ownerType:'platform',ownerId:0,accountKind:'clearing',currency:'YER',balanceMinor:-500};
 const customer={id:2,ownerType:'customer',ownerId:5,accountKind:'available',currency:'YER',balanceMinor:500};
 const entry={entryId:10,referenceType:'topup',referenceId:5,currency:'YER',amountMinor:500};
 try{
  fixture([clearing,customer]);
  assert.deepEqual(await client('browser').operatorLedgerAccounts(browser),[clearing,customer]);
  for(const bad of [[clearing,clearing],[{...clearing,ownerType:'other'}],[{...clearing,accountKind:'other'}],[{...clearing,id:0}],[{...clearing,extra:1}]]){
   fixture(bad);
   await assert.rejects(client('browser').operatorLedgerAccounts(browser),rejected(503));
  }
  fixture({code:'forbidden'},403);
  await assert.rejects(client('browser').operatorLedgerAccounts(browser),rejected(403));

  fixture([entry]);
  assert.deepEqual(await client('browser').operatorLedgerEntries(browser),[entry]);
  for(const bad of [[entry,entry],[{...entry,referenceType:'other'}],[{...entry,amountMinor:0}]]){
   fixture(bad);
   await assert.rejects(client('browser').operatorLedgerEntries(browser),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('operator commission agreements and settlement enforce contracts',async()=>{
 const commission={storeId:7,storeName:'مخبز الأمل',commissionBps:500};
 const unsettled={orderId:19,storeId:7,currency:'YER',totalMinor:900,commissionBps:500};
 const settled={entryId:55,referenceType:'order_settle',referenceId:19,currency:'YER',amountMinor:900};
 try{
  fixture([commission]);
  assert.deepEqual(await client('browser').operatorStoreCommissions(browser),[commission]);
  for(const bad of [[commission,commission],[{...commission,commissionBps:5001}],[{...commission,storeName:''}],[{...commission,extra:1}]]){
   fixture(bad);
   await assert.rejects(client('browser').operatorStoreCommissions(browser),rejected(503));
  }

  fixture([unsettled]);
  assert.deepEqual(await client('browser').operatorUnsettledOrders(browser),[unsettled]);
  const unknownTerms={...unsettled,commissionBps:null};
  fixture([unknownTerms]);
  assert.deepEqual(await client('browser').operatorUnsettledOrders(browser),[unknownTerms]);
  fixture([{...unsettled,commissionBps:undefined}]);
  await assert.rejects(client('browser').operatorUnsettledOrders(browser),rejected(503));
  for(const bad of [[unsettled,unsettled],[{...unsettled,commissionBps:-1}],[{...unsettled,totalMinor:0}]]){
   fixture(bad);
   await assert.rejects(client('browser').operatorUnsettledOrders(browser),rejected(503));
  }

  const badReqs=fixture([]);
  await assert.rejects(client('browser').settleOperatorOrder(browser,0),rejected(400));
  assert.equal(badReqs.length,0);

  const sReqs=fixture(settled);
  assert.deepEqual(await client('browser').settleOperatorOrder(browser,19),settled);
  assert.equal(sReqs[0].method,'POST');
  fixture({...settled,referenceType:'order_hold'});
  await assert.rejects(client('browser').settleOperatorOrder(browser,19),rejected(503));
  fixture({code:'conflict'},409);
  await assert.rejects(client('browser').settleOperatorOrder(browser,19),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('commission policy writes bind the store, revision and request identity',async()=>{
 const policy={storeId:7,storeName:'مخبز الأمل',commissionBps:500,revision:2,canManage:true};
 const input={commissionBps:500,revision:1,requestId:'82010000-0000-4000-8000-000000000001'};
 const api=client('browser');
 try{
  const reads=fixture([policy]);
  assert.deepEqual(await api.operatorCommissionPolicies(browser),[policy]);
  assert.equal(new URL(reads[0].url).pathname,'/operator/commission-policies');
  for(const bad of [[policy,policy],[{...policy,revision:-1}],[{...policy,canManage:1}],[{...policy,extra:true}]]){
   fixture(bad);
   await assert.rejects(api.operatorCommissionPolicies(browser),rejected(503));
  }
  const invalid=fixture(policy);
  for(const bad of [{...input,revision:-1},{...input,requestId:'bad'},{...input,commissionBps:5001}])
   await assert.rejects(api.setStoreCommissionPolicy(browser,7,bad),rejected(400));
  assert.equal(invalid.length,0);
  const writes=fixture(policy);
  assert.deepEqual(await api.setStoreCommissionPolicy(browser,7,input),policy);
  assert.equal(new URL(writes[0].url).pathname,'/operator/stores/7/commission-policy');
  assert.equal(writes[0].method,'PUT');
  assert.deepEqual(await writes[0].json(),input);
  for(const bad of [{...policy,storeId:8},{...policy,commissionBps:400},{...policy,revision:4},{...policy,canManage:false}]){
   fixture(bad);
   await assert.rejects(api.setStoreCommissionPolicy(browser,7,input),rejected(503));
  }
 }finally{global.fetch=originalFetch;}
});

test('synthetic agreement preview validates exact amounts and scoped versions',async()=>{
 const version={versionId:'82010000-0000-4000-8000-000000000001',storeId:7,currency:'YER',commissionBps:4999,
  commissionBasis:'order_total',collector:'platform',paymentMode:'wallet',rounding:'truncate_minor',
  effectiveFrom:'2030-01-01T00:00:00Z',effectiveUntil:'2030-02-01T00:00:00Z',scope:'synthetic_preview',
  consented:false,reviewed:false,scheduled:false};
 const total=Number.MAX_SAFE_INTEGER;
 const row={version,totalMinor:total,commissionMinor:4502698907445021,merchantMinor:4504500347295970};
 try{
  const requests=fixture([row]);
  assert.deepEqual(await client('browser').operatorAgreementPreview(browser,7,total),[row]);
  assert.equal(requests[0].method,'GET');
  assert.equal(new URL(requests[0].url).searchParams.get('totalMinor'),String(total));
  for(const bad of [[row,row],[{...row,version:{...version,storeId:8}}],[{...row,commissionMinor:row.commissionMinor+1}],
   [{...row,merchantMinor:0}],[{...row,extra:true}]]){
   fixture(bad);await assert.rejects(client('browser').operatorAgreementPreview(browser,7,total),rejected(503));
  }
  const noRequests=fixture([]);
  for(const amount of [-1,1.5,Number.MAX_SAFE_INTEGER+1])
   await assert.rejects(client('browser').operatorAgreementPreview(browser,7,amount),rejected(400));
  assert.equal(noRequests.length,0);
  fixture([]);assert.deepEqual(await client('browser').operatorAgreementPreview(browser,7,0),[]);
  fixture({code:'forbidden'},403);await assert.rejects(client('browser').operatorAgreementPreview(browser,7,0),rejected(403));
 }finally{global.fetch=originalFetch}
});

test('synthetic merchant consent binds one exact scoped version and validates readback',async()=>{
 const versionId='82010000-0000-4000-8000-000000000001';
 const evidenceRef='82010000-0000-4000-8000-000000000002';
 const terms={versionId,storeId:7,currency:'YER',commissionBps:0,commissionBasis:'order_total',collector:'platform',paymentMode:'wallet',rounding:'truncate_minor',effectiveFrom:'2030-01-01T00:00:00Z',effectiveUntil:'2030-02-01T00:00:00Z',scope:'synthetic_preview',consented:false,reviewed:false,scheduled:false};
 try{
  fixture([terms]);
  assert.deepEqual(await client('browser').merchantAgreementVersions(browser,7),[terms]);
  for(const bad of [[terms,terms],[{...terms,storeId:8}],[{...terms,reviewed:true}],[{...terms,scheduled:true}],[{...terms,scope:'production'}],[{...terms,effectiveUntil:terms.effectiveFrom}],[{...terms,commissionBps:null}]]){
   fixture(bad);
   await assert.rejects(client('browser').merchantAgreementVersions(browser,7),rejected(503));
  }
  const noRequests=fixture({});
  await assert.rejects(client('browser').consentMerchantAgreementVersion(browser,0,versionId),rejected(400));
  await assert.rejects(client('browser').consentMerchantAgreementVersion(browser,7,'invalid'),rejected(400));
  assert.equal(noRequests.length,0);
  const calls=fixture({versionId,evidenceRef});
  assert.deepEqual(await client('browser').consentMerchantAgreementVersion(browser,7,versionId),{versionId,evidenceRef});
  assert.equal(calls[0].method,'POST');
  fixture({versionId:evidenceRef,evidenceRef});
  await assert.rejects(client('browser').consentMerchantAgreementVersion(browser,7,versionId),rejected(503));
  fixture({code:'conflict'},409);
  await assert.rejects(client('browser').consentMerchantAgreementVersion(browser,7,versionId),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('self-service registration and account profile endpoints enforce contracts',async()=>{
 const profile={personId:10001,merchantState:'none',captainState:'none',isOperator:false};
 try{
  fixture(profile);
  assert.deepEqual(await client('browser').me(browser),profile);
  for(const bad of [{...profile,extra:1},{...profile,merchantState:'invalid'},{...profile,captainState:'suspended'},{...profile,personId:0},{...profile,isOperator:'no'}]){
   fixture(bad);
   await assert.rejects(client('browser').me(browser),rejected(503));
  }
  fixture({...profile,captainState:'inactive'});
  assert.deepEqual(await client('browser').me(browser),{...profile,captainState:'inactive'});
  fixture({code:'not_found'},404);
  await assert.rejects(client('browser').me(browser),rejected(404));
  fixture({code:'forbidden'},403);
  await assert.rejects(client('browser').applyMerchant(browser),rejected(403));

  for(const [call,expectedState] of [
   [c=>c.registerPerson(browser),profile],
   [c=>c.applyMerchant(browser),{...profile,merchantState:'pending'}],
   [c=>c.applyCaptain(browser),{...profile,captainState:'pending'}]
  ]){
   const reqs=fixture(expectedState);
   assert.deepEqual(await call(client('browser')),expectedState);
   assert.equal(reqs[0].method,'POST');
  }

  const regCalls=[];
  global.fetch=async(url,init)=>{
   regCalls.push({url,init});
   return new Response(JSON.stringify(regCalls.length===1?{id:'reg-flow'}:{session_token:'invalid token'}),{status:200,headers:{'Content-Type':'application/json'}});
  };
  await assert.rejects(client('native').register('fresh@example.invalid','secret-pass'),rejected(503));
  assert.equal(regCalls[0].init.redirect,'error');
  assert.equal(regCalls[1].init.redirect,'manual');
 }finally{global.fetch=originalFetch}
});

test('scoped inventory readback validates association, bounded evidence and denial',async()=>{
 const uid='b2900000-0000-4000-8000-000000000001';
 const movement={id:'1',orderId:null,kind:'opening',origin:'legacy_baseline',previousUnit:null,unit:'piece',availableBefore:null,availableAfter:5,quantity:null,recordedAt:'2026-01-01T00:00:00Z'};
 const reservation={orderId:9,quantity:2,unit:'piece',state:'held',origin:'legacy_snapshot',recordedAt:'2026-01-01T00:00:00Z',resolvedAt:null};
 const detail={storeId:7,itemId:8,stockId:uid,skuId:'b2900000-0000-4000-8000-000000000002',unit:'piece',availableQty:5,heldQty:'2',recentReservations:[reservation],moreReservations:false,recentMovements:[movement],moreMovements:false};
 try{
  let requests=fixture(detail);
  assert.deepEqual(await client('native').stockDetail(native,7,8),detail);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/items/8/stock');
  assert.equal(requests[0].headers.get('X-Session-Token'),native.token);
  for(const invalid of [{...detail,storeId:6},{...detail,itemId:6},{...detail,heldQty:2},{...detail,stockId:'not-a-uuid'},
   {...detail,recentMovements:Array(21).fill(movement)},{...detail,recentMovements:[movement,movement]},
   {...detail,recentReservations:[{...reservation,state:['held']}]},{...detail,recentReservations:[{...reservation,customerName:'private'}]},
   {...detail,recentMovements:[{...movement,availableBefore:0}]}]){
   fixture(invalid);await assert.rejects(client('native').stockDetail(native,7,8),rejected(503));
  }
  fixture({code:'not_found'},404);await assert.rejects(client('native').stockDetail(native,7,8),rejected(404));
  requests=fixture(detail);await assert.rejects(client('native').stockDetail(native,7,0),rejected(400));assert.equal(requests.length,0);
 }finally{global.fetch=originalFetch}
});

test('branch stock transfer verifies exact receipt scope and current Stock',async()=>{
 const stockId='a0710000-0000-4000-8000-000000000001',branchId='a0710000-0000-4000-8000-000000000002';
 const requestId='a0710000-0000-4000-8000-000000000003';
 const input={requestId,branchId,direction:'to_branch',quantity:3,revision:'1'};
 const receipt={requestId,branchId,direction:'to_branch',quantity:3,revision:'2',
  storeId:7,itemId:8,stockId,unit:'piece',branchName:'Branch',availableAfter:5,branchAvailableAfter:3};
 const read=()=>client('native').transferStock(native,7,8,stockId,input);
 try{
  const request=fixture(receipt);
  assert.deepEqual(await read(),receipt);
  assert.equal(new URL(request[0].url).pathname,'/stores/7/items/8/stock/locations');
  assert.equal(request[0].method,'POST');
  for(const bad of [{...receipt,quantity:4},{...receipt,branchId:requestId},{...receipt,requestId:branchId},
   {...receipt,stockId:branchId},{...receipt,storeId:6},{...receipt,itemId:9},{...receipt,availableAfter:-1}]){
   fixture(bad);await assert.rejects(read(),rejected(503));
  }
  const snapshot={storeId:7,itemId:8,stockId,unit:'piece',availableQty:5,revision:'2',
   branches:[{id:branchId,name:'Branch',enabled:true,availableQty:3}],lastTransfer:receipt};
  fixture(snapshot);assert.deepEqual(await client('native').stockLocations(native,7,8),snapshot);
  for(const bad of [{...snapshot,branches:[...snapshot.branches,...snapshot.branches]},{...snapshot,lastTransfer:{...receipt,stockId:branchId}}]){
   fixture(bad);await assert.rejects(client('native').stockLocations(native,7,8),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('stock receiving validates delivery scope and balance',async()=>{
 const stockId='a0710000-0000-4000-8000-000000000001';
 const requestId='a0710000-0000-4000-8000-000000000003';
 const input={requestId,stockId,quantity:4,reference:'delivery-1'};
 const receipt={...input,storeId:7,itemId:8,unit:'piece',availableBefore:3,availableAfter:7};
 try{
  const requests=fixture(receipt);
  assert.deepEqual(await client('native').receiveStock(native,7,8,input),receipt);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/items/8/stock/receipts');
  for(const bad of [{...receipt,reference:'other'},{...receipt,availableAfter:8},{...receipt,itemId:9}]){
   fixture(bad);await assert.rejects(client('native').receiveStock(native,7,8,input),rejected(503));
  }
  const none=fixture(receipt);
  await assert.rejects(client('native').receiveStock(native,7,8,{...input,quantity:0}),rejected(400));
  await assert.rejects(client('native').receiveStock(native,7,8,{...input,reference:'  '}),rejected(400));
  assert.equal(none.length,0);
 }finally{global.fetch=originalFetch}
});

test('branch receiving binds the catalogue and location identities',async()=>{
 const stockId='a0710000-0000-4000-8000-000000000001';
 const branchId='a0710000-0000-4000-8000-000000000002';
 const locationStockId='a0710000-0000-4000-8000-000000000003';
 const input={requestId:'a0710000-0000-4000-8000-000000000004',stockId,branchId,quantity:4,reference:'delivery-1'};
 const receipt={...input,locationStockId,storeId:7,itemId:8,unit:'piece',availableBefore:3,availableAfter:7};
 try{
  fixture(receipt);
  assert.deepEqual(await client('native').receiveStock(native,7,8,input),receipt);
  for(const bad of [{...receipt,branchId:stockId},{...receipt,locationStockId:stockId},
   Object.fromEntries(Object.entries(receipt).filter(([k])=>k!=='locationStockId'))]){
   fixture(bad);await assert.rejects(client('native').receiveStock(native,7,8,input),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('central stock count validates held quantities and exact replay scope',async()=>{
 const stockId='a0710000-0000-4000-8000-000000000001';
 const requestId='a0710000-0000-4000-8000-000000000003';
 const input={requestId,stockId,expectedMovement:'9007199254740995',physicalQty:8};
 const receipt={requestId,stockId,expectedMovement:input.expectedMovement,physicalQty:8,
  storeId:7,itemId:8,unit:'piece',heldQty:3,availableBefore:7,availableAfter:5};
 const count=()=>client('native').countStock(native,7,8,input);
 try{
  const requests=fixture(receipt);
  assert.deepEqual(await count(),receipt);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/items/8/stock/count');
  assert.deepEqual(await requests[0].json(),input);
  for(const bad of [{...receipt,heldQty:2},{...receipt,itemId:9},{...receipt,stockId:requestId},
   {...receipt,expectedMovement:'2'},{...receipt,availableBefore:-1},{...receipt,extra:true}]){
   fixture(bad);await assert.rejects(count(),rejected(503));
  }
  const none=fixture(receipt);
  await assert.rejects(client('native').countStock(native,7,8,{...input,physicalQty:-1}),rejected(400));
  await assert.rejects(client('native').countStock(native,7,8,{...input,expectedMovement:'9223372036854775808'}),rejected(400));
  assert.equal(none.length,0);
 }finally{global.fetch=originalFetch}
});

test('branch count requires the matching branch and stock in its receipt',async()=>{
 const stockId='a0710000-0000-4000-8000-000000000001';
 const branchId='a0710000-0000-4000-8000-000000000002';
 const requestId='a0710000-0000-4000-8000-000000000003';
 const input={requestId,stockId,branchId,expectedMovement:'19',physicalQty:8};
 const receipt={...input,storeId:7,itemId:8,unit:'piece',heldQty:3,availableBefore:7,availableAfter:5};
 try{
  fixture(receipt);
  assert.deepEqual(await client('native').countStock(native,7,8,input),receipt);
  for(const bad of [{...receipt,branchId:requestId},Object.fromEntries(Object.entries(receipt).filter(([k])=>k!=='branchId'))]){
   fixture(bad);await assert.rejects(client('native').countStock(native,7,8,input),rejected(503));
  }
  const none=fixture(receipt);
  await assert.rejects(client('native').countStock(native,7,8,{...input,branchId:'invalid'}),rejected(400));
  assert.equal(none.length,0);
 }finally{global.fetch=originalFetch}
});

test('older inventory movement pages preserve scope and exact exclusive cursor order',async()=>{
 const stockId='b2900000-0000-4000-8000-000000000001';
 const before='9007199254740995';
 const opening={id:'1',orderId:null,kind:'opening',origin:'native',previousUnit:null,unit:'piece',availableBefore:null,availableAfter:7,quantity:null,recordedAt:'2026-01-01T00:00:00Z'};
 const recount={...opening,id:'9007199254740994',kind:'recount',previousUnit:'piece',availableBefore:7,availableAfter:6};
 const page={storeId:7,itemId:8,stockId,movements:[recount,opening],more:false};
 const read=()=>client('native').stockMovements(native,7,8,stockId,before);
 try{
  const requests=fixture(page);
  assert.deepEqual(await read(),page);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/items/8/stock/movements');
  assert.equal(new URL(requests[0].url).searchParams.get('before'),before);
  assert.equal(requests[0].method,'GET');
  for(const invalid of [{...page,itemId:9},{...page,storeId:6},{...page,stockId:'b2900000-0000-4000-8000-000000000002'},
   {...page,more:true},{...page,movements:[opening,recount]},{...page,movements:[recount,recount]},
   {...page,movements:[{...recount,id:before}]}]){
   fixture(invalid);await assert.rejects(read(),rejected(503));
  }
  const calls=fixture(page);
  await assert.rejects(client('native').stockMovements(native,7,8,stockId,'9223372036854775808'),rejected(400));
  assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch}
});

test('older stock reservations verify scope and reject a repeated anchor',async()=>{
 const stockId='b2900000-0000-4000-8000-000000000001';
 const before=20;
 const row={orderId:27,quantity:2,unit:'piece',state:'released',origin:'legacy_snapshot',recordedAt:'2026-01-01T00:00:00Z',resolvedAt:null};
 const page={storeId:7,itemId:8,stockId,reservations:[row],more:false};
 const read=()=>client('native').stockReservations(native,7,8,stockId,before);
 try{
  const requests=fixture(page);
  assert.deepEqual(await read(),page);
  assert.equal(requests[0].method,'GET');
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/items/8/stock/reservations');
  assert.equal(new URL(requests[0].url).searchParams.get('before'),'20');
  for(const invalid of [{...page,itemId:9},{...page,storeId:6},{...page,stockId:'b2900000-0000-4000-8000-000000000002'},
   {...page,more:true},{...page,reservations:[row,row]},{...page,reservations:[{...row,orderId:before}]},
   {...page,reservations:[{...row,origin:'native'}]}]){
   fixture(invalid);await assert.rejects(read(),rejected(503));
  }
  fixture({error:'not_found'},404);await assert.rejects(read(),rejected(404));
  const calls=fixture(page);
  await assert.rejects(client('native').stockReservations(native,7,8,stockId,Number.MAX_SAFE_INTEGER+1),rejected(400));
  assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch}
});

test('inventory movements retain exact previous and current unit and balance effects',async()=>{
 const initial={id:'1',orderId:null,kind:'opening',origin:'native',previousUnit:null,unit:'piece',availableBefore:null,availableAfter:7,quantity:null,recordedAt:'2026-01-01T00:00:00Z'};
 const recount={...initial,id:'2',kind:'recount',previousUnit:'piece',availableBefore:7,availableAfter:6};
 const changed={...recount,id:'3',kind:'unit_recount',unit:'box',availableBefore:6,availableAfter:2};
 const reserve={...changed,id:'4',kind:'reserve',previousUnit:'box',orderId:9,availableBefore:2,availableAfter:1,quantity:1};
 const release={...reserve,id:'5',kind:'release',availableBefore:1,availableAfter:2};
 const consume={...reserve,id:'6',orderId:10,kind:'consume',availableBefore:1,availableAfter:1};
 const detail={storeId:7,itemId:8,stockId:'b2900000-0000-4000-8000-000000000001',skuId:'b2900000-0000-4000-8000-000000000002',unit:'box',availableQty:1,heldQty:'0',recentReservations:[],moreReservations:false,recentMovements:[],moreMovements:false};
 try{
  for(const movement of [initial,recount,changed,reserve,release,consume]){
   const snapshot={...detail,recentMovements:[movement]};
   fixture(snapshot);
   assert.deepEqual(await client('native').stockDetail(native,7,8),snapshot);
  }
  for(const movement of [
   {...changed,previousUnit:'box'},{...changed,previousUnit:null},{...recount,unit:'box'},
   {...reserve,availableAfter:2},{...reserve,quantity:2},{...reserve,previousUnit:'piece'},
   {...release,availableBefore:2},{...release,quantity:2},{...consume,availableAfter:0},
   {...consume,availableAfter:2},{...reserve,quantity:null},{...changed,availableBefore:null}
  ]){
   fixture({...detail,recentMovements:[movement]});
   await assert.rejects(client('native').stockDetail(native,7,8),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('shared offer contract accepts only exact scoped immutable receipt',async()=>{
 const body={requestId:'b3200000-0000-4000-8000-000000000001',sourceRevision:'1',priceMinor:200,currency:'YER',available:false};
 const receipt={storeId:7,sourceItemId:8,itemId:9,...body};
 try{
  let requests=fixture(receipt);
  assert.deepEqual(await client('native').createSharedOffer(native,7,8,body),receipt);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/items/8/shared-offers');
  assert.deepEqual(await requests[0].json(),body);
  for(const invalid of [{...receipt,storeId:6},{...receipt,sourceItemId:6},{...receipt,itemId:8},{...receipt,priceMinor:201},{...receipt,stockQty:4},{...receipt,available:true}]){
   fixture(invalid);await assert.rejects(client('native').createSharedOffer(native,7,8,body),rejected(503));
  }
  fixture({code:'conflict'},409);await assert.rejects(client('native').createSharedOffer(native,7,8,body),rejected(409));
  requests=fixture(receipt);await assert.rejects(client('native').createSharedOffer(native,7,8,{...body,priceMinor:-1}),rejected(400));assert.equal(requests.length,0);
 }finally{global.fetch=originalFetch}
});

test('explicit zero price is preserved and absent or invalid prices are rejected',async()=>{
 const item={id:11,storeId:7,title:'Free',unit:'piece',priceMinor:0,currency:'YER',stockQty:3,available:true,revision:'1'};
 const body={requestId:'b3400000-0000-4000-8000-000000000001',title:item.title,unit:item.unit,priceMinor:0,currency:item.currency,stockQty:3,available:true};
 const share={requestId:'b3400000-0000-4000-8000-000000000002',sourceRevision:'1',priceMinor:0,currency:'YER',available:false};
 const receipt={storeId:7,sourceItemId:11,itemId:12,...share};
 try{
  fixture([item]);assert.deepEqual(await client('native').items(native,7),[item]);
  fixture(receipt);assert.deepEqual(await client('native').createSharedOffer(native,7,11,share),receipt);
  for(const priceMinor of [undefined,null,-1,0.5,Number.MAX_SAFE_INTEGER+1,'0']){
   const requests=fixture(item);
   await assert.rejects(client('native').createSharedOffer(native,7,11,{...share,priceMinor}),rejected(400));
   assert.equal(requests.length,0);
   fixture([{...item,priceMinor}]);await assert.rejects(client('native').items(native,7),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('reviewed mixed and free pickup orders preserve exact prices and payment semantics',async()=>{
 const paid={itemId:2,title:'Bread',unit:'piece',unitPriceMinor:300,quantity:2,lineTotalMinor:600};
 const free={itemId:3,title:'Free',unit:'piece',unitPriceMinor:0,quantity:2,lineTotalMinor:0};
 const order={id:8,storeId:7,revision:'1',status:'pending',paymentStatus:'unpaid',currency:'YER',totalMinor:600,items:[paid,free]};
 const body={requestId:'b3400000-0000-4000-8000-000000000003',storeId:7,items:[paid,free].map(line=>({itemId:line.itemId,quantity:line.quantity,expected:{title:line.title,unit:line.unit,priceMinor:line.unitPriceMinor,currency:'YER'}}))};
 let result=[];
 try{
  global.fetch=async()=>Response.json(result,{headers:{'X-Merchant-Context':'a'.repeat(64)}});
  const api=client('browser');await api.list(browser);
  result=order;assert.deepEqual(await api.checkout(browser,body),order);
  for(const bad of [{...free,lineTotalMinor:1},{...free,unitPriceMinor:null},{...free,lineTotalMinor:-1},{...free,unitPriceMinor:undefined}]){
   result={...order,items:[paid,bad]};await assert.rejects(api.checkout(browser,body),rejected(503));
  }
  const freeBody={...body,items:[body.items[1]]};
  const freeOrder={...order,totalMinor:0,items:[free],paymentStatus:'not_required'};
  result=freeOrder;assert.deepEqual(await api.checkout(browser,freeBody),freeOrder);
  for(const bad of ['unpaid','held','settled','released']){
   result={...freeOrder,paymentStatus:bad};await assert.rejects(api.checkout(browser,freeBody),rejected(503));
  }
  result={...order,paymentStatus:'not_required'};await assert.rejects(api.checkout(browser,body),rejected(503));
  result={...freeOrder,status:'ready',deliveryStatus:'offered'};await assert.rejects(api.checkout(browser,freeBody),rejected(503));
  await assert.rejects(api.pay(browser,freeOrder,body.requestId),rejected(400));
 }finally{global.fetch=originalFetch}
});

test('retained availability commands validate the same input as the write contract',async()=>{
 const base={acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:false,revision:'7'};
 assert.equal(validStoreAvailabilityInput(base),true);
 const week=Array.from({length:7},()=>[]);
 assert.equal(validStoreAvailabilityInput({...base,scheduleEnabled:true,weeklyHours:week,closedDates:[],serviceAreaIds:[]}),true);
 for(const value of [null,[],{...base,extra:true},{...base,revision:'0'},{...base,pauseReason:' bad'},
  {...base,acceptingOrders:true},{...base,pickupEnabled:false},{...base,scheduleEnabled:true},
  {...base,weeklyHours:week},{...base,closedDates:['2027-02-30']},{...base,serviceAreaIds:[1,1]},
  {...base,storeDeliveryEnabled:'true'}])assert.equal(validStoreAvailabilityInput(value),false);
 const api=client('browser');
 try{
  const calls=fixture([]);await assert.rejects(api.setStoreAvailability(browser,7,{...base,revision:'0'}),rejected(400));
  assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch}
});

test('availability reconciliation compares each requested setting and ignores omitted settings',()=>{
 const week=[[{opensAt:'09:00',closesAt:'10:00'}],[],[],[],[],[],[]];
 const current={acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,
  storeDeliveryEnabled:true,platformDeliveryEnabled:false,scheduleEnabled:true,weeklyHours:week,
  closedDates:['2027-01-01','2027-02-01'],serviceAreas:[{serviceAreaId:2},{serviceAreaId:9}],revision:'8'};
 const input={acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,revision:'7'};
 assert.equal(matchesStoreAvailabilityInput(input,current),true);
 const full={...input,storeDeliveryEnabled:true,platformDeliveryEnabled:false,scheduleEnabled:true,
  weeklyHours:[[{closesAt:'10:00',opensAt:'09:00'}],[],[],[],[],[],[]],
  closedDates:['2027-02-01','2027-01-01'],serviceAreaIds:[9,2]};
 assert.equal(matchesStoreAvailabilityInput(full,current),true);
 for(const changed of [{acceptingOrders:true},{pauseReason:'سبب آخر'},{pickupEnabled:false},{deliveryEnabled:false},
  {storeDeliveryEnabled:false},{platformDeliveryEnabled:true},{scheduleEnabled:false},
  {weeklyHours:Array.from({length:7},()=>[])},{closedDates:[]},{serviceAreaIds:[2]}]){
  assert.equal(matchesStoreAvailabilityInput({...full,...changed},current),false,JSON.stringify(changed));
 }
});

test('store operating availability and published store eligibility enforce contracts',async()=>{
 const week=[[],[],[],[],[],[],[]];
 const area={cityId:1,countryCode:'YE',cityName:'عدن',serviceAreaId:3,serviceAreaName:'المعلا'};
 const pubOpen={categoryId:4,id:7,name:'متجر التفاؤل',city:'صنعاء',address:'شارع حدة',activity:'بقالة',acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,storeDeliveryEnabled:true,platformDeliveryEnabled:true,scheduleEnabled:false,openNow:true,timeZone:'Asia/Aden',weeklyHours:week,serviceAreas:[]};
 const pubPaused={...pubOpen,id:8,acceptingOrders:false,pauseReason:'جرد المخزون',deliveryEnabled:false};
 const availOpen={acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,storeDeliveryEnabled:true,platformDeliveryEnabled:true,outsidePlatformHoursPolicy:'delivery_only',scheduleEnabled:false,openNow:true,timeZone:'Asia/Aden',weeklyHours:week,closedDates:[],serviceAreas:[],revision:'1'};
 const availPaused={acceptingOrders:false,pauseReason:'جرد المخزون',pickupEnabled:true,deliveryEnabled:false,storeDeliveryEnabled:true,platformDeliveryEnabled:true,outsidePlatformHoursPolicy:'delivery_only',scheduleEnabled:false,openNow:true,timeZone:'Asia/Aden',weeklyHours:week,closedDates:[],serviceAreas:[],revision:'2'};
 try{
  const scheduled={...pubOpen,scheduleEnabled:true,openNow:false,
   weeklyHours:[[{opensAt:'09:00',closesAt:'12:00'}],[],[],[],[],[],[]],
   nextOpeningAt:'2030-01-06T06:00:00Z'};
  let detail=scheduled;
  global.fetch=async request=>Response.json(new URL(request.url).pathname.endsWith('/items')?[]:detail);
  assert.equal((await client('browser').shop(7)).store.nextOpeningAt,scheduled.nextOpeningAt);
  assert.equal((await client('browser').publicStore(7)).nextOpeningAt,scheduled.nextOpeningAt);
  detail={...scheduled,id:8};
  await assert.rejects(client('browser').publicStore(7),rejected(503));
  detail=scheduled;
  await assert.rejects(client('browser').publicStore(0),rejected(400));
  global.fetch=async()=>Response.json({}, {status:404});
  await assert.rejects(client('browser').publicStore(7),rejected(404));
  global.fetch=async request=>Response.json(new URL(request.url).pathname.endsWith('/items')?[]:detail);
  const seen=[],offer={id:11,storeId:7,title:'أرز',unit:'كيلو',priceMinor:250,currency:'YER',stockQty:3};
  global.fetch=async request=>{
   const url=new URL(request.url);seen.push(url);
   return Response.json(url.pathname.endsWith('/items')?[offer]:detail);
  };
  assert.deepEqual((await client('browser').shop(7,true,[11,14])).offers,[offer]);
  assert.equal(seen.find(url=>url.pathname.endsWith('/items')).searchParams.get('itemIds'),'11,14');
  await assert.rejects(client('browser').shop(7,true,[14]),rejected(503));
  await assert.rejects(client('browser').shop(7,true,[]),rejected(400));
  global.fetch=async request=>Response.json(new URL(request.url).pathname.endsWith('/items')?[]:detail);
  for(const indexable of [true,false]){
   const searchMetadata={path:'/store/7',title:'متجر التفاؤل | بثواني',description:'وصف المتجر',
    robots:indexable?'index,follow':'noindex,follow',siteName:'بثواني'};
   detail={...scheduled,indexable,searchMetadata};
   const store=(await client('browser').shop(7)).store;
   assert.equal(store.indexable,indexable);
   assert.deepEqual(store.searchMetadata,searchMetadata);
   for(const invalid of [{...searchMetadata,path:'//other.example/store/7'},
    {...searchMetadata,path:'/store/8'},{...searchMetadata,robots:indexable?'noindex,follow':'index,follow'},
    {...searchMetadata,title:''},{...searchMetadata,extra:true}]){
    detail={...scheduled,indexable,searchMetadata:invalid};
    await assert.rejects(client('browser').shop(7),rejected(503));
   }
  }
  detail={...scheduled,indexable:'true'};
  await assert.rejects(client('browser').shop(7),rejected(503));
  for(const invalid of [
   {...scheduled,nextOpeningAt:'2030-02-30T06:00:00Z'},
   {...scheduled,nextOpeningAt:'2030-01-06T06:00:00'},
   {...scheduled,openNow:true},
   {...scheduled,acceptingOrders:false},
   {...scheduled,weeklyHours:week},
  ]){
   detail=invalid;
   await assert.rejects(client('browser').shop(7),rejected(503));
  }
  fixture([{...pubOpen,serviceAreas:[area]},pubPaused]);
  assert.deepEqual(await client('browser').marketplace(),[{...pubOpen,serviceAreas:[area]},pubPaused]);
  const publishedAt='2026-12-26T12:30:00.123456Z';
  fixture([{...pubOpen,publishedAt}]);
  assert.equal((await client('browser').marketplace())[0].publishedAt,publishedAt);
  for(const invalid of ['2026-02-30T12:30:00Z','2026-12-26T12:30:00','2026-12-26T12:30:00+03:00','yesterday',null]){
   fixture([{...pubOpen,publishedAt:invalid}]);
   await assert.rejects(client('browser').marketplace(),rejected(503));
  }
  for(const bad of [[{...pubOpen,acceptingOrders:'yes'}],[{...pubOpen,pauseReason:'سبب'}],[{...pubOpen,pickupEnabled:false,deliveryEnabled:false}],[{...pubOpen,pickupEnabled:'yes'}],[{...pubOpen,extra:1}],[{...pubPaused,pauseReason:' محاط'}],[{...pubOpen,scheduleEnabled:false,openNow:false}],[{...pubOpen,scheduleEnabled:true,openNow:true}],[{...pubOpen,serviceAreas:[{...area,countryCode:'ye'}]}],[{...pubOpen,serviceAreas:[area,area]}],[{...pubOpen,storeDeliveryEnabled:'yes'}],[{...pubOpen,storeDeliveryEnabled:false,platformDeliveryEnabled:false}]]){
   fixture(bad);
   await assert.rejects(client('browser').marketplace(),rejected(503));
  }

  const legacyPublished={...pubOpen};
  delete legacyPublished.serviceAreas;
  delete legacyPublished.storeDeliveryEnabled;
  delete legacyPublished.platformDeliveryEnabled;
  fixture([legacyPublished]);
  assert.deepEqual(await client('browser').marketplace(),[pubOpen]);

  const legacyAvailability={...availOpen};
  delete legacyAvailability.serviceAreas;
  delete legacyAvailability.storeDeliveryEnabled;
  delete legacyAvailability.platformDeliveryEnabled;
  const legacyRead=fixture(legacyAvailability);
  assert.deepEqual(await client('native').storeAvailability(native,7),availOpen);
  assert.equal(new URL(legacyRead[0].url).searchParams.get('includeServiceAreas'),'true');
  assert.equal(new URL(legacyRead[0].url).searchParams.get('includeDeliverySources'),'true');
  const oldWrite={...legacyAvailability,revision:'2'};
  fixture(oldWrite);
  const availabilityInput={acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1'};
  assert.deepEqual(await client('native').setStoreAvailability(native,7,availabilityInput),{...availOpen,revision:'2'});
  fixture(oldWrite);
  await assert.rejects(client('native').setStoreAvailability(native,7,{...availabilityInput,serviceAreaIds:[]}),rejected(503));
  fixture(oldWrite);
  await assert.rejects(client('native').setStoreAvailability(native,7,{...availabilityInput,storeDeliveryEnabled:false,platformDeliveryEnabled:true}),rejected(503));

  fixture(availOpen);
  assert.deepEqual(await client('native').storeAvailability(native,7),availOpen);
  fixture({...availOpen,platformCityId:3,outsidePlatformHoursPolicy:'all_orders',revision:'2'});
  assert.deepEqual(await client('native').setStoreAvailability(native,7,{...availabilityInput,platformCityId:3,outsidePlatformHoursPolicy:'all_orders'}),
   {...availOpen,platformCityId:3,outsidePlatformHoursPolicy:'all_orders',revision:'2'});
  fixture(availOpen);
  await assert.rejects(client('native').setStoreAvailability(native,7,{...availabilityInput,platformCityId:3}),rejected(503));
  for(const bad of [{...availOpen,platformCityId:0},{...availOpen,outsidePlatformHoursPolicy:'unknown'}]){
   fixture(bad);
   await assert.rejects(client('native').storeAvailability(native,7),rejected(503));
  }
  for(const bad of [{...availOpen,pauseReason:'سبب'},{...availOpen,pickupEnabled:false,deliveryEnabled:false},{...availOpen,deliveryEnabled:'no'},{...availOpen,revision:'0'},{...availOpen,acceptingOrders:'yes'},{...availOpen,extra:1},{...availOpen,closedDates:['2027-02-29']},{...availOpen,closedDates:['2027-01-01','2027-01-01']},{...availOpen,scheduleEnabled:false,openNow:false},{...availOpen,scheduleEnabled:true,openNow:true},{...availOpen,serviceAreas:[{...area,cityName:' عدن'}]},{...availOpen,serviceAreas:[area,area]},{...availOpen,storeDeliveryEnabled:'yes'},{...availOpen,storeDeliveryEnabled:false,platformDeliveryEnabled:false}]){
   fixture(bad);
   await assert.rejects(client('native').storeAvailability(native,7),rejected(503));
  }

  const badReqs=fixture([]);
  await assert.rejects(client('native').setStoreAvailability(native,0,{acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,revision:'1'}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:true,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,revision:'1'}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:true,pauseReason:'',pickupEnabled:false,deliveryEnabled:false,revision:'1'}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:' جرد',pickupEnabled:true,deliveryEnabled:true,revision:'1'}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,revision:'0'}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,revision:'1',scheduleEnabled:true}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,revision:'1',scheduleEnabled:true,weeklyHours:[[{opensAt:'09:00',closesAt:'09:00'}],[],[],[],[],[],[]]}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,revision:'1',closedDates:['2027-02-29']}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,revision:'1',closedDates:['2027-01-01','2027-01-01']}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,revision:'1',serviceAreaIds:[0]}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد',pickupEnabled:true,deliveryEnabled:true,revision:'1',serviceAreaIds:[3,3]}),rejected(400));
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1',storeDeliveryEnabled:false,platformDeliveryEnabled:false}),rejected(400));
  assert.equal(badReqs.length,0);

  assert.equal(isValidServiceAreaIds([]),true);
  assert.equal(isValidServiceAreaIds([3,9]),true);
  assert.equal(isValidServiceAreaIds([0]),false);
  assert.equal(isValidServiceAreaIds([3,3]),false);
  assert.equal(isValidServiceAreaIds(Array.from({length:201},(_,index)=>index+1)),false);

  const reqs=fixture(availPaused);
  assert.deepEqual(await client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد المخزون',pickupEnabled:true,deliveryEnabled:false,revision:'1'}),availPaused);
  assert.equal(reqs[0].method,'PUT');
  assert.deepEqual(await reqs[0].json(),{acceptingOrders:false,pauseReason:'جرد المخزون',pickupEnabled:true,deliveryEnabled:false,revision:'1'});

  const scheduledHours=[[{opensAt:'22:00',closesAt:'02:00'}],[{opensAt:'02:00',closesAt:'04:00'}],[],[],[],[],[]];
  assert.equal(isValidWeeklyHours(scheduledHours),true);
  assert.equal(isValidWeeklyHours([[{opensAt:'22:00',closesAt:'02:00'}],[{opensAt:'01:59',closesAt:'04:00'}],[],[],[],[],[]]),false);
  assert.equal(isValidWeeklyHours([[{opensAt:'09:00',closesAt:'12:00'},{opensAt:'12:00',closesAt:'24:00'}],[],[],[],[],[],[]]),true);
  assert.equal(isValidWeeklyHours([[{opensAt:'09:00',closesAt:'12:00'},{opensAt:'11:59',closesAt:'13:00'}],[],[],[],[],[],[]]),false);
  assert.equal(isValidWeeklyHours([[{opensAt:'00:00',closesAt:'24:00'}],[],[],[],[],[],[]]),true);
  assert.equal(isValidWeeklyHours([[{opensAt:'24:00',closesAt:'24:00'}],[],[],[],[],[],[]]),false);
  assert.equal(isValidWeeklyHours([[{opensAt:'09:00',closesAt:'10:00',extra:true}],[],[],[],[],[],[]]),false);
  assert.equal(isValidWeeklyHours([[...Array.from({length:9},()=>({opensAt:'09:00',closesAt:'10:00'}))],[],[],[],[],[],[]]),false);

  const scheduleReq=fixture({...availOpen,scheduleEnabled:true,openNow:false,weeklyHours:scheduledHours,revision:'2'});
  assert.deepEqual(await client('native').setStoreAvailability(native,7,{acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1',scheduleEnabled:true,weeklyHours:scheduledHours}),{...availOpen,scheduleEnabled:true,openNow:false,weeklyHours:scheduledHours,revision:'2'});
  assert.deepEqual(await scheduleReq[0].json(),{acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1',scheduleEnabled:true,weeklyHours:scheduledHours});

  const closures=['2027-01-02','2026-12-30'];
  const sortedClosures=[...closures].sort();
  const closureReq=fixture({...availOpen,closedDates:sortedClosures,revision:'2'});
  assert.deepEqual(await client('native').setStoreAvailability(native,7,{acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1',closedDates:closures}),{...availOpen,closedDates:sortedClosures,revision:'2'});
  assert.deepEqual(await closureReq[0].json(),{acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1',closedDates:sortedClosures});

  const area2={cityId:1,countryCode:'YE',cityName:'عدن',serviceAreaId:9,serviceAreaName:'المنصورة'};
  const areasReq=fixture({...availOpen,serviceAreas:[area,area2],revision:'2'});
  assert.deepEqual(await client('native').setStoreAvailability(native,7,{acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1',serviceAreaIds:[9,3]}),{...availOpen,serviceAreas:[area,area2],revision:'2'});
  assert.deepEqual(await areasReq[0].json(),{acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1',serviceAreaIds:[3,9]});
  const sourcesReq=fixture({...availOpen,storeDeliveryEnabled:false,platformDeliveryEnabled:true,revision:'2'});
  assert.deepEqual(await client('native').setStoreAvailability(native,7,{acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1',storeDeliveryEnabled:false,platformDeliveryEnabled:true}),{...availOpen,storeDeliveryEnabled:false,platformDeliveryEnabled:true,revision:'2'});
  assert.deepEqual(await sourcesReq[0].json(),{acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1',storeDeliveryEnabled:false,platformDeliveryEnabled:true});
  fixture({...availOpen,serviceAreas:[area],revision:'2'});
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,revision:'1',serviceAreaIds:[3,9]}),rejected(503));

  fixture({...availPaused,revision:'1'});
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد المخزون',pickupEnabled:true,deliveryEnabled:false,revision:'1'}),rejected(503));
  fixture({...availPaused,deliveryEnabled:true});
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد المخزون',pickupEnabled:true,deliveryEnabled:false,revision:'1'}),rejected(503));
  fixture({code:'conflict'},409);
  await assert.rejects(client('native').setStoreAvailability(native,7,{acceptingOrders:false,pauseReason:'جرد المخزون',pickupEnabled:true,deliveryEnabled:false,revision:'1'}),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('checkout and orders enforce handover method and delivery destination snapshots',async()=>{
 const paid={itemId:1,title:'خبز',unit:'رغيف',unitPriceMinor:300,quantity:2,lineTotalMinor:600};
 const free={itemId:2,title:'هدية',unit:'قطعة',unitPriceMinor:0,quantity:1,lineTotalMinor:0};
 const destInput={serviceAreaId:5,address:'شارع حدة مبنى 9',recipientName:'علي أحمد'};
 const destSnapshot={serviceAreaId:5,cityName:'صنعاء',serviceAreaName:'حدة',address:'شارع حدة مبنى 9',recipientName:'علي أحمد'};
 const deliveryBody={
  requestId:'d4500000-0000-4000-8000-000000000001',
  storeId:7,
  items:[{itemId:1,quantity:2,expected:{title:'خبز',unit:'رغيف',priceMinor:300,currency:'YER'}}],
  handoverMethod:'delivery',
  deliverySource:'bthwani',
  deliveryDestination:destInput,
 };
 const deliveryOrder={
  id:11,storeId:7,status:'pending',paymentStatus:'unpaid',handoverMethod:'delivery',deliverySource:'bthwani',deliveryDestination:destSnapshot,
  currency:'YER',totalMinor:600,revision:'1',items:[paid],
 };
 let result=[];
 try{
  global.fetch=async()=>Response.json(result,{headers:{'X-Merchant-Context':'b'.repeat(64)}});
  const api=client('browser');await api.list(browser);
  await assert.rejects(api.checkout(browser,{...deliveryBody,deliveryDestination:undefined}),rejected(400));
  await assert.rejects(api.checkout(browser,{...deliveryBody,handoverMethod:'pickup'}),rejected(400));
  await assert.rejects(api.checkout(browser,{...deliveryBody,deliverySource:'unknown'}),rejected(400));
  await assert.rejects(api.checkout(browser,{...deliveryBody,deliveryDestination:{...destInput,address:' شارع'}}),rejected(400));
  await assert.rejects(api.checkout(browser,{...deliveryBody,items:[{itemId:2,quantity:1,expected:{title:'هدية',unit:'قطعة',priceMinor:0,currency:'YER'}}]}),rejected(400));

  result=deliveryBody;
  assert.deepEqual(await api.saveCheckoutAttempt(browser,deliveryBody),deliveryBody);
  const cashBody={...deliveryBody,paymentMode:'cash'};
  result=cashBody;
  assert.deepEqual(await api.saveCheckoutAttempt(browser,cashBody),cashBody);
  await assert.rejects(api.saveCheckoutAttempt(browser,{...cashBody,deliverySource:'store'}),rejected(400));
  await assert.rejects(api.saveCheckoutAttempt(browser,{...cashBody,paymentMode:'other'}),rejected(400));
  const confirmedCash={...cashBody,riskConfirmed:true};
  result=confirmedCash;
  assert.deepEqual(await api.saveCheckoutAttempt(browser,confirmedCash),confirmedCash);
  await assert.rejects(api.saveCheckoutAttempt(browser,{...cashBody,riskConfirmed:'yes'}),rejected(400));
  await assert.rejects(api.saveCheckoutAttempt(browser,{...deliveryBody,riskConfirmed:true}),rejected(400));

  result=deliveryOrder;
  assert.deepEqual(await api.checkout(browser,deliveryBody),deliveryOrder);
  const pinned={...deliveryBody,deliveryDestination:{...destInput,latitude:15.3,longitude:44.2}};
  const pinnedOrder={...deliveryOrder,deliveryDestination:{...destSnapshot,latitude:15.3,longitude:44.2}};
  result=pinnedOrder;
  assert.deepEqual(await api.checkout(browser,pinned),pinnedOrder);
  await assert.rejects(api.checkout(browser,{...pinned,deliveryDestination:{...destInput,latitude:15.3}}),rejected(400));
  await assert.rejects(api.checkout(browser,{...pinned,deliveryDestination:{...destInput,latitude:91,longitude:44.2}}),rejected(400));
  result={...pinnedOrder,deliveryDestination:{...pinnedOrder.deliveryDestination,longitude:44.3}};
  await assert.rejects(api.checkout(browser,pinned),rejected(503));

  result={...deliveryOrder,deliverySource:'store'};
  const legacyBody={...deliveryBody};delete legacyBody.deliverySource;
  assert.deepEqual(await api.checkout(browser,legacyBody),result);

  result={...deliveryOrder,deliverySource:'store'};
  assert.deepEqual(await api.checkout(browser,{...deliveryBody,deliverySource:'store'}),result);

  result={...deliveryOrder,handoverMethod:'pickup',deliverySource:undefined,deliveryDestination:undefined};
  await assert.rejects(api.checkout(browser,deliveryBody),rejected(503));
  result={...deliveryOrder,deliveryDestination:{...destSnapshot,address:'عنوان مختلف'}};
  await assert.rejects(api.checkout(browser,deliveryBody),rejected(503));
  result={...deliveryOrder,totalMinor:0,paymentStatus:'not_required',items:[free]};
  await assert.rejects(api.customerOrders(browser),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('a transport error reaches read recovery consistently but never retries a write',async()=>{
 const sent=[];
 try{
  global.fetch=async req=>{
   sent.push(req.method);
   throw new Error('native connection interrupted before a response');
  };
  await assert.rejects(client('native').list(native),rejected(503));
  await assert.rejects(client('browser').createCity(browser,{name:'مدينة تجريبية',countryCode:'YE'}),rejected(503));
  assert.deepEqual(sent,['GET','POST']);
  const denied=fixture({code:'forbidden'},403);
  await assert.rejects(client('native').list(native),rejected(403));
  assert.equal(denied.length,1);
 }finally{global.fetch=originalFetch}
});

test('customer saved addresses enforce contracts, defaults and revisions',async()=>{
 const addr1={id:11,label:'المنزل',serviceAreaId:3,cityId:1,countryCode:'YE',cityName:'عدن',serviceAreaName:'المعلا',serviceAreaActive:true,address:'شارع مدرم مبنى 4',recipientName:'علي صالح',isDefault:true,revision:'1'};
 const addr2={...addr1,id:12,label:'العمل',isDefault:false};
 try{
  fixture([addr1,addr2]);
  assert.deepEqual(await client('browser').customerAddresses(browser),[addr1,addr2]);
  for(const bad of [
   [{...addr1,isDefault:true},{...addr2,isDefault:true}],
   [{...addr1},{...addr1}],
   [{...addr1,countryCode:'ye'}],
   [{...addr1,revision:'0'}],
   [{...addr1,extra:1}],
  ]){
   fixture(bad);
   await assert.rejects(client('browser').customerAddresses(browser),rejected(503));
  }

  const badReqs=fixture([]);
  await assert.rejects(client('browser').createCustomerAddress(browser,{label:'',serviceAreaId:3,address:'شارع 1',recipientName:'علي',isDefault:true}),rejected(400));
  await assert.rejects(client('browser').createCustomerAddress(browser,{label:'المنزل',serviceAreaId:0,address:'شارع 1',recipientName:'علي',isDefault:true}),rejected(400));
  await assert.rejects(client('browser').updateCustomerAddress(browser,0,{label:'المنزل',serviceAreaId:3,address:'شارع 1',recipientName:'علي',isDefault:true,revision:'1'}),rejected(400));
  await assert.rejects(client('browser').updateCustomerAddress(browser,11,{label:'المنزل',serviceAreaId:3,address:'شارع 1',recipientName:'علي',isDefault:true,revision:'0'}),rejected(400));
  await assert.rejects(client('browser').deleteCustomerAddress(browser,11,'0'),rejected(400));
  assert.equal(badReqs.length,0);

  fixture(addr1,201);
  assert.deepEqual(await client('browser').createCustomerAddress(browser,{label:'المنزل',serviceAreaId:3,address:'شارع مدرم مبنى 4',recipientName:'علي صالح',isDefault:true}),addr1);

  const updated={...addr1,label:'البيت',revision:'2'};
  fixture(updated);
  assert.deepEqual(await client('browser').updateCustomerAddress(browser,11,{label:'البيت',serviceAreaId:3,address:'شارع مدرم مبنى 4',recipientName:'علي صالح',isDefault:true,revision:'1'}),updated);

  fixture(addr1);
  await assert.rejects(client('browser').updateCustomerAddress(browser,11,{label:'البيت',serviceAreaId:3,address:'شارع مدرم مبنى 4',recipientName:'علي صالح',isDefault:true,revision:'1'}),rejected(503));

  const delReqs=[];
  global.fetch=async request=>{
   delReqs.push(request);
   return new Response(null,{status:204});
  };
  await client('browser').deleteCustomerAddress(browser,11,'2');
  assert.equal(delReqs[0].method,'DELETE');
  assert.equal(new URL(delReqs[0].url).searchParams.get('revision'),'2');
 }finally{global.fetch=originalFetch}
});

test('return evidence preserves missing, conflicting and settled payment distinctions',async()=>{
 const item={orderId:19,storeId:7,itemId:3,title:'Returned pack',unit:'piece',soldQuantity:2,returnedQuantity:1,
  condition:'damaged',inspectedAt:'2026-12-17T01:00:00Z',reason:'damaged_item',currency:'YER',orderTotalMinor:900,
  lineTotalMinor:700,paymentState:'settled',holdEntryId:21,releaseEntryId:null,settlementEntryId:22};
 const load=before=>client('browser').operatorReturnPaymentEvidence(browser,before);
 try{
  const page={items:[item],more:false};
  const calls=fixture({...page,couponEvidenceIncluded:true});
  assert.deepEqual(await load({orderId:24,itemId:3}),page);
  assert.equal(new URL(calls[0].url).searchParams.get('beforeOrder'),'24');
  assert.equal(new URL(calls[0].url).searchParams.get('beforeItem'),'3');
  assert.equal(new URL(calls[0].url).searchParams.get('includeCoupon'),'true');
  fixture(page);await assert.rejects(load(),rejected(503));
  assert.equal(calls[0].method,'GET');
  for(const wrong of [{...item,returnedQuantity:3},{...item,lineTotalMinor:901},{...item,holdEntryId:null},
   {...item,paymentState:'held'},{...item,paymentState:'no_evidence'}]){
   fixture({items:[wrong],more:false,couponEvidenceIncluded:true});
   await assert.rejects(load(),rejected(503));
  }
  fixture({...page,more:true,couponEvidenceIncluded:true});await assert.rejects(load(),rejected(503));
  fixture({...page,couponEvidenceIncluded:true});await assert.rejects(load({orderId:19,itemId:3}),rejected(503));
  const conflict={...item,paymentState:'evidence_conflict',settlementEntryId:null};
  fixture({items:[conflict],more:false,couponEvidenceIncluded:true});
  assert.equal((await load()).items[0].paymentState,'evidence_conflict');
  fixture({error:'unavailable'},503);await assert.rejects(load(),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('return evidence attestation binds exact requested version and rejects different or pending receipts',async()=>{
 const version='a'.repeat(64);
 const receipt={version,state:'recorded',recordedAt:'2026-12-17T01:00:00Z'};
 const attest=()=>client('browser').attestReturnPaymentEvidence(browser,19,3,version);
 try{
  const requests=fixture(receipt);
  assert.deepEqual(await attest(),receipt);
  assert.equal(new URL(requests[0].url).pathname,'/operator/returns/19/items/3/evidence-attestation');
  assert.equal(requests[0].method,'PUT');
  await client('browser').attestReturnPaymentEvidence(browser,19,3,version,true);
  assert.equal((await requests[1].clone().json()).couponReviewed,true);

  for(const bad of [{...receipt,version:'b'.repeat(64)},{...receipt,state:'pending',recordedAt:null},{...receipt,recordedAt:null}]){
   fixture(bad);await assert.rejects(attest(),rejected(503));
  }
  fixture({error:'conflict'},409);await assert.rejects(attest(),rejected(409));
  const invalid=fixture(receipt);
  await assert.rejects(client('browser').attestReturnPaymentEvidence(browser,19,3,'A'.repeat(64)),rejected(400));
  assert.equal(invalid.length,0);
 }finally{global.fetch=originalFetch}
});

test('customer order pages validate scope, descending cutoff and selected state',async()=>{
 const line={itemId:2,title:'Bread',unit:'loaf',unitPriceMinor:300,quantity:2,lineTotalMinor:600};
 const past={id:8,storeId:7,revision:'1',status:'cancelled',paymentStatus:'unpaid',currency:'YER',totalMinor:600,items:[line]};
 const scope='b'.repeat(64);
 let result={items:[past],more:false},calls=0;
 try{
  global.fetch=async request=>{
   const url=new URL(request.url);
   if(url.pathname==='/stores')return Response.json([],{headers:{'X-Merchant-Context':scope}});
   assert.equal(url.pathname,'/orders/page');
   assert.equal(url.searchParams.get('state'),'past');
   assert.equal(url.searchParams.get('before'),'10');
   assert.equal(request.headers.get('X-Merchant-Context'),scope);
   calls++;
   return Response.json(result);
  };
  const api=client('browser');
  const read=()=>api.customerOrderPage(browser,'past',10);
  await assert.rejects(read(),rejected(400));
  await api.list(browser);
  assert.deepEqual(await read(),result);
  for(const invalid of [
   {items:[past],more:true},
   {items:[past,{...past,id:9}],more:false},
   {items:[{...past,id:10}],more:false},
   {items:[past,past],more:false},
   {items:[{...past,status:'pending'}],more:false},
  ]){
   result=invalid;
   await assert.rejects(read(),rejected(503));
  }
  assert.equal(calls,6);
 }finally{global.fetch=originalFetch}
});

test('Customer receipt rejects returns that do not belong to an acknowledged sold line',async()=>{
 const api=client('browser');
 const review={orderId:19,reason:'damaged_item',submittedAt:'2026-12-17T01:00:00Z',acknowledgedAt:'2026-12-17T02:00:00Z'};
 const returned={orderId:19,itemId:3,quantity:1,receivedAt:'2026-12-17T03:00:00Z',inspectedAt:'2026-12-17T04:00:00Z',condition:'damaged'};
 const completed={id:19,storeId:7,revision:'6',status:'completed',paymentStatus:'held',currency:'YER',totalMinor:900,
  items:[{itemId:3,title:'Pack',unit:'piece',unitPriceMinor:450,quantity:2,lineTotalMinor:900}],
  afterDeliveryReview:review,returnedItems:[returned]};
 const read=()=>api.customerOrderByID(browser,19,true,true);
 try{
  global.fetch=async()=>Response.json([],{headers:{'X-Merchant-Context':'a'.repeat(64)}});
  await api.list(browser);
  const requests=fixture(completed);
  assert.deepEqual(await read(),completed);
  assert.equal(new URL(requests[0].url).searchParams.get('includeReturnInspection'),'true');
  const notInspected={...returned,condition:null,inspectedAt:null};
  fixture({...completed,returnedItems:[notInspected]});
  assert.deepEqual((await read()).returnedItems,[notInspected]);
  for(const bad of [
   {...completed,status:'ready'},
   {...completed,afterDeliveryReview:{...review,orderId:20}},
   {...completed,afterDeliveryReview:{...review,reason:'missing_item'}},
   {...completed,afterDeliveryReview:{...review,acknowledgedAt:null}},
   {...completed,afterDeliveryReview:{...review,acknowledgedAt:'2026-12-16T02:00:00Z'}},
   {...completed,afterDeliveryReview:{...review,submittedAt:'yesterday'}},
   {...completed,returnedItems:{item:returned}},
   {...completed,returnedItems:[]},
   {...completed,returnedItems:[returned,returned]},
   ...[
    {orderId:20},{itemId:77},{quantity:3},{quantity:0},{quantity:1.5},{quantity:'1'},
    {receivedAt:'2026-12-17T01:00:00Z'},{receivedAt:'invalid'},
    {inspectedAt:'2026-12-17T02:00:00Z'},{inspectedAt:null},{inspectedAt:'invalid'},{condition:null},
   ].map(change=>({...completed,returnedItems:[{...returned,...change}]})),
  ]){
   fixture(bad);
   await assert.rejects(read(),rejected(503));
  }
  fixture({code:'not_found'},404);assert.equal(await read(),null);
  fixture({code:'unavailable'},503);await assert.rejects(read(),rejected(503));
  fixture({...completed,id:20,afterDeliveryReview:{...review,orderId:20},returnedItems:[{...returned,orderId:20}]});
  await assert.rejects(read(),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('return and acknowledgement commands bind server receipts to the exact intent',async()=>{
 const api=client('browser');
 const report={orderId:19,reason:'damaged_item',submittedAt:'2026-12-17T01:00:00Z',acknowledgedAt:null};
 const acknowledged={...report,acknowledgedAt:'2026-12-17T02:00:00Z'};
 const received={orderId:19,itemId:3,quantity:1,receivedAt:'2026-12-17T03:00:00Z',inspectedAt:null,condition:null};
 const inspected={...received,inspectedAt:'2026-12-17T04:00:00Z',condition:'damaged'};
 const submit=()=>api.reportAfterDeliveryReview(browser,19,'damaged_item');
 const ack=()=>api.acknowledgeAfterDeliveryReview(browser,7,19);
 const receive=()=>api.recordReturnInspection(browser,7,19,3,{action:'receive',quantity:1});
 const inspect=()=>api.recordReturnInspection(browser,7,19,3,{action:'inspect',condition:'damaged'});
 try{
  const none=fixture(report);
  for(const send of [submit,ack,receive,inspect])await assert.rejects(send(),rejected(400));
  assert.equal(none.length,0);
  global.fetch=async()=>Response.json([],{headers:{'X-Merchant-Context':'a'.repeat(64)}});
  await api.list(browser);
  for(const [send,good,bad] of [
   [submit,report,[{...report,orderId:20},{...report,reason:'wrong_item'}]],
   [ack,acknowledged,[report,{...acknowledged,orderId:20}]],
   [receive,received,[{...received,orderId:20},{...received,itemId:4},{...received,quantity:2}]],
   [inspect,inspected,[{...inspected,condition:'inconclusive'},received]],
  ]){
   const calls=fixture(good);
   assert.deepEqual(await send(),good);
   assert.equal(calls[0].method,'PUT');
   assert.equal(calls[0].headers.get('X-Merchant-Context'),'a'.repeat(64));
   for(const receipt of bad){fixture(receipt);await assert.rejects(send(),rejected(503));}
   fixture({code:'conflict'},409);await assert.rejects(send(),rejected(409));
  }
  const blocked=fixture(received);
  await assert.rejects(api.reportAfterDeliveryReview(browser,0,'damaged_item'),rejected(400));
  await assert.rejects(api.reportAfterDeliveryReview(browser,19,'refund'),rejected(400));
  await assert.rejects(api.acknowledgeAfterDeliveryReview(browser,0,19),rejected(400));
  await assert.rejects(api.acknowledgeAfterDeliveryReview(browser,7,0),rejected(400));
  for(const body of [{action:'receive',quantity:0},{action:'receive',quantity:10001},
   {action:'receive',quantity:1.1},{action:'inspect',condition:'paid'}]){
   await assert.rejects(api.recordReturnInspection(browser,7,19,3,body),rejected(400));
  }
  assert.equal(blocked.length,0);
 }finally{global.fetch=originalFetch}
});

test('Merchant history rejects another Store or a response inconsistent with its requested window',async()=>{
 const api=client('native');
 const row={id:19,storeId:7,revision:'1',status:'pending',currency:'YER',totalMinor:450,
  items:[{itemId:3,title:'Pack',unit:'piece',unitPriceMinor:450,quantity:1,lineTotalMinor:450}]};
 const read=()=>api.storeOrderPage(native,7,'active',20);
 try{
  const calls=fixture({items:[row],more:false});
  assert.deepEqual(await read(),{items:[row],more:false});
  const target=new URL(calls[0].url);
  assert.equal(target.pathname,'/stores/7/orders/page');
  assert.equal(target.searchParams.get('before'),'20');
  for(const response of [
   {items:[{...row,storeId:8}],more:false},{items:[{...row,status:'completed'}],more:false},
   {items:[{...row,id:20}],more:false},{items:[row],more:true},{items:[row],more:false,other:'unexpected'},
  ]){
   fixture(response);await assert.rejects(read(),rejected(503));
  }
  fixture({code:'not_found'},404);await assert.rejects(read(),rejected(404));
  const blocked=fixture({items:[],more:false});
  for(const [id,state,before] of [[0,'active',undefined],[7,'unknown',undefined],[7,'active',0]]){
   await assert.rejects(api.storeOrderPage(native,id,state,before),rejected(400));
  }
  assert.equal(blocked.length,0);
 }finally{global.fetch=originalFetch}
});

test('Store branch directory rejects another Store, duplicate branch and stale mutation receipts',async()=>{
 const api=client('native');
 const id='a0710000-0000-4000-8000-000000000002';
 const branch={id,storeId:7,name:'Branch',address:'Street',serviceAreaId:4,serviceAreaName:'Area',cityName:'City',
  enabled:true,areaActive:true,pickupPublic:false,revision:'3'};
 const input={name:branch.name,address:branch.address,serviceAreaId:branch.serviceAreaId,enabled:true,pickupPublic:false,revision:'2'};
 try{
  const read=fixture([branch]);
  assert.deepEqual(await api.storeBranches(native,7),[branch]);
  assert.equal(read[0].method,'GET');
  for(const bad of [
   {items:[branch]},[branch,branch],[{...branch,storeId:9}],[{...branch,areaActive:'true'}],
   [{...branch,serviceAreaId:0}],[{...branch,enabled:1}],[{...branch,revision:'0'}],
   [{...branch,pickupPublic:null}],[{...branch,id:'not-a-branch'}],[{...branch,cityName:' '}],
  ]){
   fixture(bad);await assert.rejects(api.storeBranches(native,7),rejected(503));
  }
  const calls=fixture(branch);
  assert.deepEqual(await api.saveStoreBranch(native,7,id,input),branch);
  assert.deepEqual(await calls[0].json(),input);
  for(const wrong of [
   {...branch,id:'a0710000-0000-4000-8000-000000000003'},
   {...branch,name:'Other'},{...branch,address:'Other'},{...branch,serviceAreaId:5},
   {...branch,enabled:false},{...branch,pickupPublic:true},{...branch,revision:'1'},{...branch,revision:'4'},
  ]){
   fixture(wrong);await assert.rejects(api.saveStoreBranch(native,7,id,input),rejected(503));
  }
  fixture({code:'stale'},409);await assert.rejects(api.saveStoreBranch(native,7,id,input),rejected(409));
  const blocked=fixture(branch);
  for(const bad of [{...input,serviceAreaId:0},{...input,pickupPublic:'true'},{...input,enabled:0},
   {...input,revision:'00'},{...input,revision:'9223372036854775808'},{...input,address:''}]){
   await assert.rejects(api.saveStoreBranch(native,7,id,bad),rejected(400));
  }
  assert.equal(blocked.length,0);
 }finally{global.fetch=originalFetch}
});

test('return payment evidence refuses contradictory or duplicated journal facts',async()=>{
 const api=client('browser');
 const item={orderId:19,storeId:7,itemId:3,title:'Returned pack',unit:'piece',soldQuantity:2,returnedQuantity:1,
  condition:'damaged',inspectedAt:'2026-12-17T01:00:00Z',reason:'damaged_item',currency:'YER',orderTotalMinor:900,
  lineTotalMinor:700,paymentState:'held',holdEntryId:21,releaseEntryId:null,settlementEntryId:null};
 const read=()=>api.operatorReturnPaymentEvidence(browser);
 const released={...item,paymentState:'released',releaseEntryId:22};
 const free={...item,orderTotalMinor:0,lineTotalMinor:0,paymentState:'not_required',holdEntryId:null};
 const absent={...item,paymentState:'no_evidence',holdEntryId:null};
 try{
  for(const known of [item,released,free,absent]){
   fixture({items:[known],more:false,couponEvidenceIncluded:true});
   assert.deepEqual((await read()).items,[known]);
  }
  for(const bad of [
   {...free,holdEntryId:21},{...free,releaseEntryId:22},{...free,settlementEntryId:23},
   {...free,orderTotalMinor:900},{...absent,orderTotalMinor:0,lineTotalMinor:0},
   {...item,releaseEntryId:22},{...item,settlementEntryId:23},
   {...released,releaseEntryId:null},{...released,holdEntryId:null},{...released,settlementEntryId:23},
   {...item,reason:'missing_item'},{...item,condition:'missing'},{...item,inspectedAt:'invalid'},
   {...item,reason:['damaged_item']},{...item,condition:['damaged']},
   {...item,paymentState:['held']},{...item,paymentState:{toString:'held'}},
   {...item,currency:'yer'},{...item,holdEntryId:0},{...item,soldQuantity:10001},
   {...item,attestation:{version:'a'.repeat(64),state:'changed',recordedAt:item.inspectedAt}},
  ]){
   fixture({items:[bad],more:false,couponEvidenceIncluded:true});
   await assert.rejects(read(),rejected(503));
  }
  fixture({items:[item,released],more:false,couponEvidenceIncluded:true});
  await assert.rejects(read(),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('Merchant follow-up only accepts actionable owned orders; exact read survives queue removal',async()=>{
 const api=client('native');
 const review={orderId:19,reason:'damaged_item',submittedAt:'2026-12-17T01:00:00Z',acknowledgedAt:null};
 const action={id:19,storeId:7,revision:'3',status:'completed',currency:'YER',totalMinor:450,
  items:[{itemId:3,title:'Pack',unit:'piece',unitPriceMinor:450,quantity:1,lineTotalMinor:450}],afterDeliveryReview:review};
 const past={...action,afterDeliveryReview:{...review,acknowledgedAt:'2026-12-17T02:00:00Z'}};
 try{
  const page=fixture({items:[action],more:false});
  assert.deepEqual((await api.storeOrderPage(native,7,'follow_up')).items,[action]);
  assert.equal(new URL(page[0].url).searchParams.get('state'),'follow_up');
  fixture({items:[past],more:false});
  await assert.rejects(api.storeOrderPage(native,7,'follow_up'),rejected(503));
  const pending={...past,returnedItems:[{orderId:19,itemId:3,quantity:1,receivedAt:'2026-12-17T03:00:00Z',condition:null,inspectedAt:null}]};
  fixture({items:[pending],more:false});
  assert.deepEqual((await api.storeOrderPage(native,7,'follow_up')).items,[pending]);
  const receipt=fixture(past);
  assert.deepEqual(await api.storeOrderByID(native,7,19),past);
  assert.equal(new URL(receipt[0].url).pathname,'/stores/7/orders/19');
  fixture({...past,storeId:8});
  await assert.rejects(api.storeOrderByID(native,7,19),rejected(503));
  fixture({code:'not_found'},404);
  assert.equal(await api.storeOrderByID(native,7,19),null);
  const blocked=fixture(past);
  await assert.rejects(api.storeOrderByID(native,7,0),rejected(400));
  assert.equal(blocked.length,0);
 }finally{global.fetch=originalFetch}
});

test('order conversations validate scope, message shape and immutable command responses',async()=>{
 const api=client('native');
 const message={id:4,role:'customer',body:'مرحبا',sentAt:'2026-12-18T00:00:00Z'};
 const key='f0800000-0000-4000-8000-000000000001';
 try{
  let requests=fixture({items:[message],more:false});
  assert.deepEqual(await api.orderMessages(native,8),{items:[message],more:false});
  assert.equal(new URL(requests[0].url).pathname,'/orders/8/conversation/messages');
  requests=fixture(message);
  assert.deepEqual(await api.sendOrderMessage(native,8,undefined,key,message.body),message);
  assert.deepEqual(await requests[0].json(),{requestId:key,body:message.body});
  await assert.rejects(api.sendOrderMessage(native,8,undefined,key,'line\nbreak'),rejected(400));
  await assert.rejects(api.orderMessages(native,0),rejected(400));
  for(const result of [{items:[message,message],more:false},{items:[],more:true},{items:[{...message,role:'operator'}],more:false}]){
   fixture(result);await assert.rejects(api.orderMessages(native,8),rejected(503));
  }
  fixture({...message,role:'merchant'});
  await assert.rejects(api.sendOrderMessage(native,8,undefined,key,message.body),rejected(503));
  fixture({error:'denied'},404);
  await assert.rejects(api.orderMessages(native,8,7),rejected(404));
 }finally{global.fetch=originalFetch}
});

test('order message notifications validate bounded pages and read acknowledgement',async()=>{
 const api=client('native');
 try{
  const item={orderId:7,latestId:12,count:2};
  let requests=fixture({items:[item],more:false});
  assert.deepEqual(await api.messageNotifications(native,9),{items:[item],more:false});
  assert.equal(new URL(requests[0].url).pathname,'/stores/9/order-message-notifications');
  for(const page of [{items:[item,item],more:false},{items:[{...item,count:0}],more:false},{items:[],more:true}]){
   fixture(page);await assert.rejects(api.messageNotifications(native),rejected(503));
  }
  fixture({items:[item],more:false});
  await assert.rejects(api.messageNotifications(native,undefined,12),rejected(503));
  requests=fixture({throughId:12});
  await api.markMessagesRead(native,7,undefined,12);
  assert.deepEqual(await requests[0].json(),{throughId:12});
  fixture({throughId:11});
  await assert.rejects(api.markMessagesRead(native,7,9,12),rejected(503));
  await assert.rejects(api.markMessagesRead(native,7,9,0),rejected(400));
 }finally{global.fetch=originalFetch}
});

test('notification history rejects malformed and nonexclusive pages',async()=>{
 const api=client('native');
 const item={id:12,orderId:7,sentAt:'2026-12-18T00:00:00Z',read:true};
 try{
  const requests=fixture({items:[item],more:false});
  assert.deepEqual(await api.messageHistory(native,9),{items:[item],more:false});
  assert.equal(new URL(requests[0].url).pathname,'/stores/9/order-message-history');
  for(const value of [{...item,read:1},{...item,sentAt:'bad'},{...item,body:'private'}]){
   fixture({items:[value],more:false});await assert.rejects(api.messageHistory(native),rejected(503));
  }
  fixture({items:[item],more:false});await assert.rejects(api.messageHistory(native,undefined,12),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('support reads and receipts reject mismatched authority and invalid page boundaries',async t=>{
 const api=client('browser');
 const createdAt='2026-01-01T00:00:00Z';
 const open={id:9,orderId:8,subject:'Missing item',state:'open',createdAt,latestMessageId:7,resolution:null};
 const resolved={...open,state:'resolved',resolution:'Checked with the Store'};
 const requestId='10000000-0000-4000-8000-000000000001';
 const operatorReply={id:11,role:'operator',body:'Checked with the Store',createdAt};
 const notice={id:11,caseId:9,kind:'reply',createdAt};
 const escalation={caseId:9,actorId:4,reason:'Review',createdAt};
 try{
  for(const [label,invoke,payload] of [
   ['another case',()=>api.supportCase(browser,9),{case:{...open,id:10},items:[],more:false}],
   ['another order in case preview',()=>api.supportCase(browser,9,true,undefined,12),{case:open,items:[],more:false}],
   ['private draft in an open case',()=>api.supportCases(browser),{items:[{...open,resolution:'Draft'}],more:false}],
   ['wrong queue state',()=>api.supportCases(browser,true,undefined,'resolved'),{items:[open],more:false}],
   ['another order in filtered queue',()=>api.supportCases(browser,true,undefined,'all',12),{items:[open],more:false}],
   ['duplicate latest activity',()=>api.supportCases(browser),{items:[open,{...open,id:10}],more:false}],
   ['partial page with a next cursor',()=>api.supportNotes(browser,9),{items:[],more:true}],
   ['history repeats the cursor',()=>api.supportNotificationHistory(browser,11),{items:[{...notice,read:true}],more:false}],
   ['history has no boolean read status',()=>api.supportNotificationHistory(browser),{items:[{...notice,read:1}],more:false}],
   ['write acknowledged another notification',()=>api.readSupportNotification(browser,11),{id:12}],
   ['case created with a different order',()=>api.createSupportCase(browser,8,requestId,open.subject,'Text'),{...open,orderId:12}],
   ['response claims another actor',()=>api.replySupportCase(browser,9,false,requestId,operatorReply.body),operatorReply],
   ['response changed investigation note',()=>api.addSupportNote(browser,9,requestId,'Expected'),{id:7,body:'Different',createdAt}],
   ['response changed escalation reason',()=>api.escalateSupportCase(browser,9,requestId,'Expected'),escalation],
   ['resolution explanation disagrees',()=>api.resolveSupportCase(browser,9,'Expected'),resolved]
  ]){
   await t.test(label,async()=>{
    const requests=fixture(payload);
    await assert.rejects(invoke(),rejected(503));
    assert.equal(requests.length,1,'reject the response without replaying the request');
   });
  }
  const blocked=fixture(null);
  await assert.rejects(api.supportCases(browser,false,undefined,'resolved'),rejected(400));
  await assert.rejects(api.supportCases(browser,false,undefined,undefined,8),rejected(400));
  await assert.rejects(api.supportCases(browser,true,undefined,'all',0),rejected(400));
  await assert.rejects(api.supportCase(browser,9,false,0),rejected(400));
  await assert.rejects(api.supportCase(browser,9,false,undefined,8),rejected(400));
  await assert.rejects(api.replySupportCase(browser,9,true,'not-a-request-id','Text'),rejected(400));
  assert.equal(blocked.length,0);
  fixture({code:'not_found'},404);
  assert.equal(await api.supportEscalation(browser,9),null);
  fixture({code:'unavailable'},503);
  await assert.rejects(api.supportEscalation(browser,9),rejected(503));
 }finally{global.fetch=originalFetch;}
});

test('discovery contracts isolate private and public review and favorite results',async t=>{
 const api=client('browser');
 const createdAt='2026-01-01T00:00:00Z';
 const customer={orderId:9,state:'pending',body:'Good'};
 const row={id:12,orderId:9,storeId:8,score:4,body:'Good',state:'pending',createdAt};
 const publicRow={id:12,score:4,body:'Good',publishedAt:createdAt};
 const favorite={storeId:8,saved:true};
 const favoriteRow={storeId:8,name:'Example'};
 try{
  for(const [label,invoke,value] of [
   ['customer review state cannot inherit text from a different order',()=>api.customerStoreReview(browser,9),{...customer,orderId:10}],
   ['unknown review state',()=>api.customerStoreReview(browser,9),{...customer,state:'hidden'}],
   ['review state must be a string',()=>api.customerStoreReview(browser,9),{...customer,state:['pending']}],
   ['unsent review contains text',()=>api.customerStoreReview(browser,9),{...customer,state:'none'}],
   ['pending review lacks body',()=>api.customerStoreReview(browser,9),{...customer,body:null}],
   ['submit receipt changed body',()=>api.customerStoreReview(browser,9,'Original'),customer],
   ['moderation decision disagrees with request',()=>api.decideStoreReview(browser,12,'rejected','Reason'),{...row,state:'published'}],
   ['moderation receipt refers to another review',()=>api.decideStoreReview(browser,12,'rejected','Reason'),{...row,id:13,state:'rejected'}],
   ['moderated entry appears in pending queue',()=>api.operatorStoreReviews(browser),{items:[{...row,state:'published'}],more:false}],
   ['invalid score or date in public reviews',()=>api.publicStoreReviews(8),{items:[{...publicRow,score:5.5}],more:false}],
   ['public review must not leak actor details',()=>api.publicStoreReviews(8),{items:[{...publicRow,orderId:9}],more:false}],
   ['public cursor is exclusive',()=>api.publicStoreReviews(8,12),{items:[publicRow],more:false}],
   ['public page size claims impossible continuation',()=>api.publicStoreReviews(8),{items:[publicRow],more:true}],
   ['saved flag is not a boolean',()=>api.favoriteStore(browser,8),{...favorite,saved:'true'}],
   ['favorite refers to another store',()=>api.favoriteStore(browser,8),{...favorite,storeId:9}],
   ['remove receipt still says saved',()=>api.setFavoriteStore(browser,8,false),favorite],
   ['private favorite page is ordered and unique',()=>api.favoriteStores(browser),{items:[favoriteRow,favoriteRow],more:false}],
   ['favorite cursor cannot be included',()=>api.favoriteStores(browser,8),{items:[favoriteRow],more:false}],
   ['unexpected metadata on a favorite row',()=>api.favoriteStores(browser),{items:[{...favoriteRow,owner:9}],more:false}]
  ]){
   await t.test(label,async()=>{
    const requests=fixture(value);
    await assert.rejects(invoke(),rejected(503));
    assert.equal(requests.length,1);
   });
  }
  const blocked=fixture(null);
  await assert.rejects(api.favoriteStores(browser,0),rejected(400));
  await assert.rejects(api.operatorStoreReviews(browser,0),rejected(400));
  await assert.rejects(api.decideStoreReview(browser,12,'published',' '),rejected(400));
  assert.equal(blocked.length,0);
  const denied=fixture({code:'forbidden'},403);
  await assert.rejects(api.favoriteStore(browser,8),rejected(403));
  await assert.rejects(api.setFavoriteStore(browser,8,true),rejected(403));
  await assert.rejects(api.favoriteStores(browser),rejected(403));
  await assert.rejects(api.customerStoreReview(browser,9,'Good'),rejected(403));
  await assert.rejects(api.decideStoreReview(browser,12,'published','Reason'),rejected(403));
  await assert.rejects(api.operatorStoreReviews(browser),rejected(403));
  await assert.rejects(api.publicStoreReviews(8),rejected(403));
  assert.equal(denied.length,7);
 }finally{global.fetch=originalFetch;}
});

test('account sessions require a bound account and validate scoped responses',async()=>{
 const api=client('browser'), session={mode:'browser'},scope='a'.repeat(64);
 const id='10000000-0000-4000-8000-000000000003';
 const item={id,authenticatedAt:'2026-01-01T00:00:00Z',expiresAt:'2026-01-02T00:00:00Z'};
 try{
  const blocked=fixture({});
  await assert.rejects(api.accountSessions(session),rejected(403));
  await assert.rejects(api.revokeAccountSession(session,id),rejected(403));
  for(const cursor of ['0','001','201','x'])await assert.rejects(api.accountSessions(session,cursor),rejected(400));
  await assert.rejects(api.revokeAccountSession(session,'wrong-id'),rejected(400));
  assert.equal(blocked.length,0);
  global.fetch=async()=>Response.json([],{headers:{'X-Merchant-Context':scope}});
  await api.list(session);
  let calls=[];
  global.fetch=async request=>{
   calls.push(request);
   assert.equal(request.headers.get('X-Merchant-Context'),scope);
   return Response.json({items:[item],next:'3'});
  };
  assert.deepEqual(await api.accountSessions(session,'2'),{items:[item],next:'3'});
  assert.equal(new URL(calls[0].url).searchParams.get('page'),'2');
  for(const body of [null,{}, {items:[{...item,id:'bad'}]}, {items:[{...item,expiresAt:null}]},
    {items:[item,item]}, {items:[],next:'201'}]){
   global.fetch=async()=>Response.json(body);
   await assert.rejects(api.accountSessions(session),rejected(503));
  }
  global.fetch=async()=>Response.json({}, {status:403});
  await assert.rejects(api.revokeAccountSession(session,id),rejected(403));
 }finally{global.fetch=originalFetch}
});

test('password changes do not proceed without a valid flow and browser CSRF data',async t=>{
 const api=client('browser');
 const id='10000000-0000-4000-8000-000000000001';
 try{
  for(const [name,body,status,want] of [
   ['requires reauthentication',{},403,403],
   ['rejects malformed flow ID',{id:'not-a-flow'},200,503],
   ['requires a browser form',{id},200,503],
   ['requires browser CSRF token',{id,ui:{nodes:[]}},200,503],
   ['requires nonnumeric CSRF token',{id,ui:{nodes:[{attributes:{name:'csrf_token',value:4}}]}},200,503]
  ]){
   await t.test(name,async()=>{
    const calls=[];
    global.fetch=async(input,init)=>{
     calls.push([input,init]);
     return new Response(JSON.stringify(body),{status,headers:{'content-type':'application/json'}});
    };
    await assert.rejects(api.changePassword(browser,'synthetic-pass'),rejected(want));
    assert.equal(calls.length,1,'invalid settings flow must not submit a password');
   });
  }
  let calls=0;
  global.fetch=async()=>{calls++;return new Response('{}')};
  await assert.rejects(api.changePassword(browser,''),rejected(400));
  assert.equal(calls,0);
 }finally{global.fetch=originalFetch;}
});
test('browser password changes require the settings flow to match the verified account',async()=>{
 const {createHash,webcrypto}=require('node:crypto');
 const originalCrypto=globalThis.crypto;
 if(!originalCrypto)globalThis.crypto=webcrypto;
 const subject='10000000-0000-4000-8000-000000000001';
 const other='10000000-0000-4000-8000-000000000002';
 const scope=createHash('sha256').update('merchant-draft:'+subject).digest('hex');
 const api=client('browser'),session={mode:'browser'};
 let flowSubject=other;
 const submissions=[];
 global.fetch=async(input,init)=>{
  if(input instanceof Request)return Response.json([],{headers:{'X-Merchant-Context':scope}});
  if(String(input).includes('/settings/browser'))return Response.json({id:subject,identity:{id:flowSubject},ui:{nodes:[{attributes:{name:'csrf_token',value:'csrf'}}]}});
  submissions.push([input,init]);
  return Response.json({state:'success'});
 };
 try{
  await api.list(session);
  await assert.rejects(api.changePassword(session,'synthetic-pass'),rejected(403));
  assert.equal(submissions.length,0);
  flowSubject=subject;
  await api.changePassword(session,'synthetic-pass');
  assert.equal(submissions.length,1);
  await assert.rejects(api.changePassword({mode:'browser'},'synthetic-pass'),rejected(403));
  assert.equal(submissions.length,1);
 }finally{global.fetch=originalFetch;if(!originalCrypto)delete globalThis.crypto;}
});

test('private order documents validate scope, format and immutable send',async()=>{
 const api=client('native');
 const key='f0800000-0000-4000-8000-000000000001';
 const document={base64:Buffer.from('%PDF-1.7 synthetic %%EOF').toString('base64')};
 const message={id:4,role:'customer',body:'مستند PDF',sentAt:'2026-12-18T00:00:00Z',document:true};
 try{
  let requests=fixture(message);
  assert.deepEqual(await api.sendOrderDocument(native,8,undefined,key,document),message);
  assert.deepEqual(await requests[0].json(),{requestId:key,body:'مستند PDF',documentBase64:document.base64});
  requests=fixture(document);
  assert.deepEqual(await api.orderDocument(native,8,7,4),document);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/orders/8/messages/4/document');
  await assert.rejects(api.sendOrderDocument(native,8,undefined,key,{base64:'AAAAAAAAAAAAAAAA'}),rejected(400));
  fixture({...message,audio:true});
  await assert.rejects(api.sendOrderDocument(native,8,undefined,key,document),rejected(503));
  fixture({base64:'not valid'});
  await assert.rejects(api.orderDocument(native,8,undefined,4),rejected(503));
  fixture({error:'not_found'},404);
  await assert.rejects(api.orderDocument(native,8,undefined,4),rejected(404));
 }finally{global.fetch=originalFetch}
});

test('private order audio validates scope, response and immutable send',async()=>{
 const api=client('native');
 const key='f0800000-0000-4000-8000-000000000001';
 const audio={mediaType:'audio/mp4',base64:'AAAAGGZ0eXBtcDQy'};
 const message={id:4,role:'customer',body:'رسالة صوتية',sentAt:'2026-12-18T00:00:00Z',audio:true};
 try{
  let requests=fixture(message);
  assert.deepEqual(await api.sendOrderAudio(native,8,undefined,key,audio),message);
  assert.deepEqual(await requests[0].json(),{requestId:key,body:'رسالة صوتية',audioType:audio.mediaType,audioBase64:audio.base64});
  requests=fixture(audio);
  assert.deepEqual(await api.orderAudio(native,8,7,4),audio);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/orders/8/messages/4/audio');
  await assert.rejects(api.orderAudio(native,8,undefined,0),rejected(400));
  await assert.rejects(api.sendOrderAudio(native,8,undefined,key,{...audio,base64:'!'}),rejected(400));
  fixture({...message,audio:false});
  await assert.rejects(api.orderMessages(native,8),rejected(503));
  fixture({...message,audio:undefined});
  await assert.rejects(api.sendOrderAudio(native,8,undefined,key,audio),rejected(503));
  fixture({...audio,mediaType:'text/plain'});
  await assert.rejects(api.orderAudio(native,8,undefined,4),rejected(503));
  fixture({error:'not_found'},404);
  await assert.rejects(api.orderAudio(native,8,undefined,4),rejected(404));
 }finally{global.fetch=originalFetch}
});

test('Android push registration is scoped to native sessions and validates acknowledgements',async()=>{
 const api=client('native');
 const id='f0800000-0000-4000-8000-000000000001';
 const token='test_token_1234567890';
 try{
  let requests=fixture({state:'registered'});
  await api.registerPushDevice(native,id,'customer',token);
  assert.equal(requests[0].method,'PUT');
  assert.deepEqual(await requests[0].json(),{role:'customer',token});
  requests=fixture({state:'removed'});
  await api.removePushDevice(native,id);
  assert.equal(requests[0].method,'DELETE');
  await assert.rejects(api.registerPushDevice(native,id,'customer','bad'),rejected(400));
  await assert.rejects(api.removePushDevice({mode:'browser'},id),rejected(400));
  fixture({state:'registered'});
  await assert.rejects(api.removePushDevice(native,id),rejected(503));
  fixture({error:'unavailable'},503);
  await assert.rejects(api.registerPushDevice(native,id,'captain',token),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('live location scopes writes and validates coordinates and responses',async()=>{
 const c=client('native'),key='12345678-1234-4234-8234-123456789abc';
 try{
  let requests=fixture({state:'started'});
  await c.startLiveLocation(native,7,key);
  assert.equal(requests[0].method,'POST');
  assert.equal(new URL(requests[0].url).pathname,'/delivery-locations/7');
  assert.deepEqual(await requests[0].json(),{sessionId:key});
  requests=fixture({state:'saved'});
  await c.writeLiveLocation(native,7,key,15,44);
  assert.deepEqual(await requests[0].json(),{sessionId:key,latitude:15,longitude:44});
  requests=fixture({latitude:15,longitude:44,updatedAt:'2026-12-18T10:00:00Z'});
  assert.equal((await c.customerLiveLocation(native,7)).latitude,15);
  await assert.rejects(c.writeLiveLocation(native,7,key,91,44),rejected(400));
  assert.equal(requests.length,1);
  fixture({latitude:91,longitude:44,updatedAt:'2026-12-18T10:00:00Z'});
  await assert.rejects(c.customerLiveLocation(native,7),rejected(503));
  requests=fixture({state:'cleared'});
  await c.clearLiveLocation(native,7,key);
  assert.equal(new URL(requests[0].url).searchParams.get('sessionId'),key);
  await assert.rejects(c.clearLiveLocation(native,7,'invalid'),rejected(400));
  assert.equal(requests.length,1);
  fixture({state:'saved'});
  await assert.rejects(c.clearLiveLocation(native,7),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('Captain mission history validates bounded exclusive pages',async()=>{
 const c=client('native');
 const row=id=>({orderId:id,storeId:3,completedAt:'2026-12-18T10:00:00Z'});
 try{
  let requests=fixture({items:[row(9),row(7)],more:false});
  assert.deepEqual((await c.captainMissionHistory(native,10)).items,[row(9),row(7)]);
  assert.equal(new URL(requests[0].url).searchParams.get('before'),'10');
  fixture({items:[row(10)],more:false});
  await assert.rejects(c.captainMissionHistory(native,10),rejected(503));
  fixture({items:[row(7),row(9)],more:false});
  await assert.rejects(c.captainMissionHistory(native),rejected(503));
  fixture({items:[{...row(7),address:'private'}],more:false});
  await assert.rejects(c.captainMissionHistory(native),rejected(503));
  fixture({items:[row(7)],more:true});
  await assert.rejects(c.captainMissionHistory(native),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('Store GTINs normalize check digits and scope writes',async()=>{
 const {normalizeGTIN}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 assert.equal(normalizeGTIN('4006381333931'),'04006381333931');
 assert.equal(normalizeGTIN('036000291452'),'00036000291452');
 assert.equal(normalizeGTIN('96385074'),'00000096385074');
 assert.equal(normalizeGTIN('4006381333932'),null);
 assert.equal(normalizeGTIN('00000000'),null);
 const c=client('native');
 try{
  let requests=fixture({gtin:''});
  assert.equal(await c.ownerGTIN(native,7,8),'');
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/items/8/gtin');
  requests=fixture({itemIds:[8]});
  assert.deepEqual(await c.findOwnerGTIN(native,7,'04006381333931'),[8]);
  fixture({itemIds:[8,8]});
  await assert.rejects(c.findOwnerGTIN(native,7,'04006381333931'),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('catalog images validate responses and keep public URLs scoped',async()=>{
 const c=client('native'),digest='a'.repeat(64),base64='YWJjZA==';
 try{
  let requests=fixture({digest:'',base64:''});
  assert.deepEqual(await c.operatorSharedVariantImage(native,8),{digest:'',base64:''});
  assert.equal(new URL(requests[0].url).pathname,'/operator/catalogue/variants/8/image');
  requests=fixture({digest,base64});
  assert.deepEqual(await c.setOperatorSharedVariantImage(native,8,'',base64),{digest,base64});
  assert.deepEqual(await requests[0].json(),{expected:'',base64});
  fixture([{itemId:8,digest}]);
  assert.deepEqual(await c.publicCatalogImages(7),[{itemId:8,uri:'http://127.0.0.1:1/public/stores/7/items/8/images/'+digest}]);
  requests=fixture([{itemId:8,digest}]);
  assert.equal((await c.publicCatalogImages(7,[8,9]))[0].itemId,8);
  assert.equal(new URL(requests[0].url).searchParams.get('itemIds'),'8,9');
  await assert.rejects(c.publicCatalogImages(7,[9]),rejected(503));
  await assert.rejects(c.publicCatalogImages(7,[8,8]),rejected(400));
  assert.deepEqual(await c.publicCatalogImages(7,[]),[]);
  fixture([{itemId:8,digest:'invalid'}]);
  await assert.rejects(c.publicCatalogImages(7),rejected(503));
  fixture({digest,base64:''});
  await assert.rejects(c.operatorSharedVariantImage(native,8),rejected(503));
  await assert.rejects(c.setOperatorSharedVariantImage(native,8,'invalid',base64),rejected(400));
 }finally{global.fetch=originalFetch}
});

test('appearance responses reject malformed and unexpected fields',async()=>{
 const c=client('browser');
 try{
  fixture({template:['classic'],accent:'#176344'});
  await assert.rejects(c.publicStoreAppearance(7),rejected(503));
  fixture({accent:'#176344',personalAllowed:true,unexpected:true});
  await assert.rejects(c.applicationAppearance('merchant'),rejected(503));
  fixture({template:'classic',accent:'#176344'});
  assert.deepEqual(await c.publicStoreAppearance(7),{template:'classic',accent:'#176344'});
  const state={revision:'1',state:'draft',draft:{template:'classic',accent:'#176344'},publishedRevision:null,history:[]};
  fixture(state);assert.deepEqual(await c.storeAppearance(browser,7),state);
  fixture({...state,state:['draft']});await assert.rejects(c.storeAppearance(browser,7),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('Store activity validates scope, period and counts and preserves denial',async()=>{
 const api=client('native');
 const activity={storeId:7,from:'2026-12-01T00:00:00Z',until:'2026-12-08T00:00:00Z',
  counts:{pending:1,accepted:0,ready:0,completed:2,cancelled:0,rejected:0}};
 try{
  const calls=fixture(activity);
  assert.deepEqual(await api.storeOrderActivity(native,7),activity);
  assert.equal(new URL(calls[0].url).pathname,'/stores/7/order-activity');
  for(const invalid of [{...activity,storeId:8},{...activity,from:'invalid'},
   {...activity,until:'2026-12-09T00:00:00Z'},
   {...activity,counts:{...activity.counts,pending:-1}},
   {...activity,counts:{...activity.counts,extra:1}},{...activity,extra:true}]){
   fixture(invalid);await assert.rejects(api.storeOrderActivity(native,7),rejected(503));
  }
  fixture({code:'not_found'},404);await assert.rejects(api.storeOrderActivity(native,7),rejected(404));
  const blocked=fixture(activity);await assert.rejects(api.storeOrderActivity(native,0),rejected(400));
  assert.equal(blocked.length,0);
 }finally{global.fetch=originalFetch}
});

test('Store performance validates period, currencies, ranking and preserves denial',async()=>{
 const api=client('native');
 const counts={pending:1,accepted:0,ready:0,completed:2,cancelled:0,rejected:0};
 const performance={storeId:7,days:7,from:'2026-12-01T00:00:00Z',until:'2026-12-08T00:00:00Z',
  counts,completedSales:[{currency:'YER',orderCount:2,totalMinor:350}],
  topItems:[{itemId:8,title:'خبز',unit:'رغيف',quantity:3,orderCount:2}]};
 const performance30={...performance,days:30,until:'2026-12-31T00:00:00Z',
  completedSales:[{currency:'USD',orderCount:1,totalMinor:500},{currency:'YER',orderCount:4,totalMinor:1300}],
  topItems:Array.from({length:5},(_,i)=>({itemId:i+1,title:'صنف',unit:'قطعة',quantity:10-i,orderCount:2}))};
 try{
  let calls=fixture(performance);
  assert.deepEqual(await api.storePerformance(native,7,7),performance);
  assert.equal(new URL(calls[0].url).pathname,'/stores/7/performance');
  assert.equal(new URL(calls[0].url).searchParams.get('days'),'7');
  calls=fixture(performance30);
  assert.deepEqual(await api.storePerformance(native,7,30),performance30);
  assert.equal(new URL(calls[0].url).searchParams.get('days'),'30');
  const measuredPerformance={...performance,topItems:[
   {itemId:9,title:'أرز',unit:'غ',measurementKind:'mass',quantity:1200,orderCount:2}
  ]};
  fixture(measuredPerformance);
  assert.deepEqual(await api.storePerformance(native,7,7),measuredPerformance);
  const invalidResponses=[
   {...performance,storeId:8},
   {...performance,days:30},
   {...performance,from:'invalid'},
   {...performance,until:'2026-12-09T00:00:00Z'},
   {...performance,counts:{...counts,pending:-1}},
   {...performance,counts:{...counts,extra:1}},
   {...performance,counts:{pending:1,accepted:0,ready:0,completed:2,cancelled:0}},
   {...performance,completedSales:[{currency:'YER',orderCount:2,totalMinor:350},{currency:'YER',orderCount:1,totalMinor:1}]},
   {...performance,completedSales:[{currency:'yer',orderCount:2,totalMinor:350}]},
   {...performance,completedSales:[{currency:'YER',orderCount:0,totalMinor:350}]},
   {...performance,completedSales:[{currency:'YER',orderCount:2,totalMinor:-1}]},
   {...performance,completedSales:[{currency:'YER',orderCount:2,totalMinor:350,extra:true}]},
   {...performance,topItems:Array.from({length:6},(_,i)=>({itemId:i+1,title:'صنف',unit:'قطعة',quantity:1,orderCount:1}))},
   {...performance,topItems:[{itemId:0,title:'خبز',unit:'رغيف',quantity:3,orderCount:2}]},
   {...performance,topItems:[{itemId:8,title:'',unit:'رغيف',quantity:3,orderCount:2}]},
   {...performance,topItems:[{itemId:8,title:'خبز',unit:'رغيف',quantity:0,orderCount:2}]},
   {...performance,topItems:[{...measuredPerformance.topItems[0],measurementKind:'unknown'}]},
   {...performance,topItems:[{...measuredPerformance.topItems[0],unit:'مل'}]},
   {...performance,topItems:[{...measuredPerformance.topItems[0],measurementKind:null}]},
   {...performance,topItems:[{itemId:8,title:'خبز',unit:'رغيف',quantity:3,orderCount:1,extra:true}]},
   {...performance,extra:true},
  ];
  for(const invalid of invalidResponses){
   fixture(invalid);await assert.rejects(api.storePerformance(native,7,7),rejected(503));
  }
  fixture({code:'not_found'},404);await assert.rejects(api.storePerformance(native,7,7),rejected(404));
  fixture({code:'unauthorized'},401);await assert.rejects(api.storePerformance(native,7,7),rejected(401));
  for(const [id,days] of [[0,7],[7,14],[7,0],[-1,7]]){
   const blocked=fixture(performance);
   await assert.rejects(api.storePerformance(native,id,days),rejected(400));
   assert.equal(blocked.length,0);
  }
 }finally{global.fetch=originalFetch}
});

test('message text rejects malformed Unicode rejected by the server',()=>{
 const {validOrderMessageBody}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 for(const value of ['مرحبا','طلب 📦','a'.repeat(1000)])assert.equal(validOrderMessageBody(value),true);
 for(const value of ['\ufffd','\ud800','\udfff','a\nb','a\u0085b','a'.repeat(1001)])
  assert.equal(validOrderMessageBody(value),false);
});

test('operatorPlatformAnalytics validates periods, payload shape, and auth errors',async()=>{
 const {productClient}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 const api=productClient('https://operator.test','https://operator.test','browser');
 const session={mode:'browser'};
 const originalFetch=global.fetch;
 const fixture=(body,status=200)=>{
  const calls=[];
  global.fetch=async(url,init)=>{calls.push({url:typeof url==='string'?url:url.url,init});return new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}})};
  return calls;
 };
 const counts={pending:1,accepted:0,ready:0,completed:2,cancelled:0,rejected:0};
 const platform={publishedStores:3,pendingStores:1,activeCaptains:2,openSupportCases:4,unsettledOrders:1};
 const summary={days:7,from:'2026-12-01T00:00:00Z',until:'2026-12-08T00:00:00Z',counts,
  completedSales:[{currency:'YER',orderCount:2,totalMinor:500}],
  topStores:[{storeId:5,storeName:'متجر النور',completedOrders:2,currency:'YER',totalMinor:500}],
  platform};
 const summary30={...summary,days:30,from:'2026-11-08T00:00:00Z',until:'2026-12-08T00:00:00Z'};
 try{
  let calls=fixture(summary);
  assert.deepEqual(await api.operatorPlatformAnalytics(session,7),summary);
  assert.equal(new URL(calls[0].url).pathname,'/operator/analytics/summary');
  assert.equal(new URL(calls[0].url).searchParams.get('days'),'7');
  calls=fixture(summary30);
  assert.deepEqual(await api.operatorPlatformAnalytics(session,30),summary30);
  assert.equal(new URL(calls[0].url).searchParams.get('days'),'30');
  const mixed={...summary,counts:{...counts,completed:3},
   completedSales:[{currency:'USD',orderCount:1,totalMinor:12},{currency:'YER',orderCount:2,totalMinor:500}],
   topStores:[...summary.topStores,{storeId:5,storeName:'متجر النور',completedOrders:1,currency:'USD',totalMinor:12}]};
  fixture(mixed);
  assert.deepEqual(await api.operatorPlatformAnalytics(session,7),mixed);
  const empty={...summary,counts:{...counts,completed:0},completedSales:[],topStores:[]};
  fixture(empty);
  assert.deepEqual(await api.operatorPlatformAnalytics(session,7),empty);
  const invalidResponses=[
   {...summary,days:30},
   {...summary,from:'invalid'},
   {...summary,until:'2026-12-09T00:00:00Z'},
   {...summary,counts:{...counts,pending:-1}},
   {...summary,platform:{...platform,openSupportCases:-1}},
   {...summary,platform:{...platform,extra:1}},
   {...summary,topStores:[{storeId:0,storeName:'أ',completedOrders:1,currency:'YER',totalMinor:10}]},
   {...summary,topStores:[{storeId:1,storeName:'',completedOrders:1,currency:'YER',totalMinor:10}]},
   {...summary,topStores:Array.from({length:6},(_,i)=>({storeId:i+1,storeName:'متجر',completedOrders:1,currency:'YER',totalMinor:10}))},
   {...summary,completedSales:[{currency:'YER',orderCount:2,totalMinor:500},{currency:'YER',orderCount:1,totalMinor:10}]},
   {...summary,counts:{...counts,completed:3}},
   {...summary,completedSales:[]},
   {...summary,topStores:[...summary.topStores,...summary.topStores]},
   {...summary,topStores:[{...summary.topStores[0],currency:'USD'}]},
   {...summary,topStores:[{...summary.topStores[0],totalMinor:501}]},
   {...summary,topStores:[{...summary.topStores[0],completedOrders:1,totalMinor:250},
    {...summary.topStores[0],storeId:6,completedOrders:2,totalMinor:250}]},
   {...summary,extra:true},
  ];
  for(const invalid of invalidResponses){
   fixture(invalid);await assert.rejects(api.operatorPlatformAnalytics(session,7),rejected(503));
  }
  fixture({code:'unauthorized'},401);await assert.rejects(api.operatorPlatformAnalytics(session,7),rejected(401));
  fixture({code:'forbidden'},403);await assert.rejects(api.operatorPlatformAnalytics(session,7),rejected(403));
  for(const badDays of [0,14,31]){
   const blocked=fixture(summary);
   await assert.rejects(api.operatorPlatformAnalytics(session,badDays),rejected(400));
   assert.equal(blocked.length,0);
  }
 }finally{global.fetch=originalFetch}
});

test('promotions coupons operations validate shapes and auth errors',async()=>{
 const {productClient}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 const api=productClient('https://operator.test','https://operator.test','browser');
 const session={mode:'browser'};
 const originalFetch=global.fetch;
 const fixture=(body,status=200)=>{
  const calls=[];
  global.fetch=async(url,init)=>{calls.push({url:typeof url==='string'?url:url.url,init});return new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}})};
  return calls;
 };
 const coupon={id:1,storeId:5,code:'SAVE10',title:'خصم ترحيبي',discountType:'percent_bps',discountValue:1000,currency:null,minSubtotalMinor:0,maxRedemptions:20,redeemedCount:0,fundingSource:'merchant',active:true,startsAt:null,expiresAt:null,revision:1,createdAt:'2026-12-19T00:00:00Z',updatedAt:'2026-12-19T00:00:00Z'};
 const opCoupon={...coupon,storeName:'متجر النور'};
 try{
  fixture([coupon]);
  assert.deepEqual(await api.storeCoupons(session,5),[coupon]);
  fixture(coupon,201);
  assert.deepEqual(await api.createStoreCoupon(session,5,{code:'SAVE10',title:'خصم ترحيبي',discountType:'percent_bps',discountValue:1000,minSubtotalMinor:0,active:true}),coupon);
  fixture({...coupon,active:false,revision:2});
  assert.equal((await api.setStoreCouponState(session,5,1,{revision:1,active:false})).active,false);
  fixture({valid:true,reason:null,code:'SAVE10',title:'خصم ترحيبي',fundingSource:'merchant',discountType:'percent_bps',discountValue:1000,discountMinor:200,finalSubtotalMinor:1800});
  assert.equal((await api.validateStoreCoupon(5,{code:'SAVE10',subtotalMinor:2000,currency:'YER'})).discountMinor,200);
  fixture([opCoupon]);
  assert.deepEqual(await api.operatorCoupons(session),[opCoupon]);
  fixture([{...coupon,fundingSource:'platform'}]);
  await assert.rejects(api.storeCoupons(session,5),rejected(503));
  fixture({code:'forbidden'},403);
  await assert.rejects(api.operatorCoupons(session),rejected(403));
  await assert.rejects(api.storeCoupons(session,0),rejected(400));
 }finally{global.fetch=originalFetch}
});

test('storeStaff operations validate shapes, roles, and auth errors',async()=>{
 const {productClient}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 const api=productClient('https://merchant.test','https://merchant.test','browser');
 const session={mode:'browser'};
 const originalFetch=global.fetch;
 const fixture=(body,status=200)=>{
  global.fetch=async()=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}});
 };
 const grant={storeId:5,personId:42,role:'orders',active:true,grantedBy:7,revision:1,createdAt:'2026-12-19T00:00:00Z',updatedAt:'2026-12-19T00:00:00Z',revokedAt:null};
 try{
  fixture([grant]);
  assert.deepEqual(await api.storeStaff(session,5),[grant]);
  fixture(grant);
  assert.deepEqual(await api.grantStoreStaff(session,5,{personId:42,role:'orders'}),grant);
  fixture({...grant,active:false,revision:2,revokedAt:'2026-12-19T01:00:00Z'});
  assert.equal((await api.revokeStoreStaff(session,5,42,{revision:1})).active,false);
  fixture([{...grant,role:'owner'}]);
  await assert.rejects(api.storeStaff(session,5),rejected(503));
  await assert.rejects(api.grantStoreStaff(session,5,{personId:42,role:'owner'}),rejected(400));
  await assert.rejects(api.revokeStoreStaff(session,5,42,{revision:0}),rejected(400));
 }finally{global.fetch=originalFetch}
});

test('fleet vehicle operations validate shapes, 404 null, and rejection note',async()=>{
 const {productClient}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 const api=productClient('https://captain.test','https://captain.test','browser');
 const session={mode:'browser'};
 const originalFetch=global.fetch;
 const fixture=(body,status=200)=>{
  global.fetch=async()=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}});
 };
 const v={captainPersonId:9,vehicleType:'motorcycle',plateNumber:'M-12',makeModel:'Honda',color:'Red',verificationState:'pending',reviewNote:'',revision:1,updatedAt:'2026-12-19T00:00:00Z'};
 const opV={...v,captainActive:true};
 try{
  fixture({code:'not_found'},404);
  assert.equal(await api.captainVehicle(session),null);
  fixture(v);
  assert.deepEqual(await api.upsertCaptainVehicle(session,{vehicleType:'motorcycle',plateNumber:'M-12',makeModel:'Honda',color:'Red',revision:0}),v);
  fixture([opV]);
  assert.deepEqual(await api.operatorVehicles(session),[opV]);
  fixture({...opV,verificationState:'verified',revision:2});
  assert.equal((await api.reviewOperatorVehicle(session,9,{revision:1,state:'verified',note:''})).verificationState,'verified');
  await assert.rejects(api.reviewOperatorVehicle(session,9,{revision:1,state:'rejected',note:'   '}),rejected(400));
  fixture([{...opV,captainActive:'yes'}]);
  await assert.rejects(api.operatorVehicles(session),rejected(503));
  fixture([{...opV,plateNumber:''}]);
  await assert.rejects(api.operatorVehicles(session),rejected(503));
  fixture({status:'upstream unavailable'},503);
  await assert.rejects(api.captainVehicle(session),rejected(503));
  const doc={captainPersonId:9,docType:'driver_license',documentNumber:'DL-1',expiresOn:'2028-12-31',verificationState:'pending',reviewNote:'',revision:1,updatedAt:'2026-12-19T00:00:00Z'};
  fixture([doc]);
  assert.deepEqual(await api.captainVehicleDocuments(session),[doc]);
  fixture(doc);
  assert.deepEqual(await api.upsertCaptainVehicleDocument(session,{docType:'driver_license',documentNumber:' DL-1 ',expiresOn:'2028-12-31',revision:0}),doc);
  await assert.rejects(api.upsertCaptainVehicleDocument(session,{docType:'driver_license',documentNumber:'DL-1',expiresOn:'bad-date',revision:0}),rejected(400));
  fixture([doc]);
  assert.deepEqual(await api.operatorVehicleDocuments(session),[doc]);
  const context={document:doc,vehicle:{vehicleType:'motorcycle',plateNumber:'M-12',makeModel:'Honda',revision:1}};
  fixture([context]);
  assert.deepEqual(await api.operatorVehicleDocumentContexts(session),[context]);
  fixture([]);
  assert.deepEqual(await api.operatorVehicleDocumentContexts(session),[]);
  fixture([{...context,vehicle:{...context.vehicle,revision:0}}]);
  await assert.rejects(api.operatorVehicleDocumentContexts(session),rejected(503));
  fixture([{...context,document:{...doc,docType:'passport'}}]);
  await assert.rejects(api.operatorVehicleDocumentContexts(session),rejected(503));
  fixture({...doc,verificationState:'verified',revision:2});
  assert.equal((await api.reviewOperatorVehicleDocument(session,9,{docType:'driver_license',revision:1,state:'verified',note:''})).verificationState,'verified');
  await assert.rejects(api.reviewOperatorVehicleDocument(session,9,{docType:'driver_license',revision:1,state:'rejected',note:'  '}),rejected(400));
  fixture([{...doc,docType:'passport'}]);
  await assert.rejects(api.captainVehicleDocuments(session),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('vehicle inspection reports preserve request identity and reject malformed responses',async()=>{
 const {productClient}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 const api=productClient('https://captain.test','https://captain.test','browser');
 const session={mode:'browser'}, originalFetch=global.fetch;
 const request={requestId:'92703000-0000-4000-8000-000000000003',vehicleRevision:1,findings:'reported',notes:'Brake noise'};
 const report={...request,id:1,captainPersonId:9,vehicleType:'car',plateNumber:'A-1',makeModel:'Toyota',reportedAt:'2026-12-19T00:00:00Z'};
 const fixture=(body,status=200)=>{global.fetch=async()=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}})};
 try{
  fixture([report]);
  assert.deepEqual(await api.captainVehicleInspections(session),[report]);
  assert.deepEqual(await api.operatorVehicleInspections(session),[report]);
  const urls=[];
  global.fetch=async url=>{urls.push(url instanceof Request ? url.url : String(url));return new Response(JSON.stringify([report]),{status:200,headers:{'Content-Type':'application/json'}})};
  assert.deepEqual(await api.captainVehicleInspections(session,2),[report]);
  assert.deepEqual(await api.operatorVehicleInspections(session,2),[report]);
  assert.ok(urls.every(url=>new URL(url).searchParams.get('before')==='2'));
  await assert.rejects(api.captainVehicleInspections(session,0),rejected(400));
  await assert.rejects(api.operatorVehicleInspections(session,1),rejected(503));
  fixture([report]);
  fixture(report);
  assert.deepEqual(await api.submitVehicleInspection(session,request),report);
  await assert.rejects(api.submitVehicleInspection(session,{...request,notes:''}),rejected(400));
  fixture({...report,vehicleRevision:2});
  await assert.rejects(api.submitVehicleInspection(session,request),rejected(503));
  fixture([{...report,findings:'approved'}]);
  await assert.rejects(api.captainVehicleInspections(session),rejected(503));
  fixture({error:'conflict'},409);
  await assert.rejects(api.submitVehicleInspection(session,request),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('logistics parcel operations validate shapes, quote requirements, and auth errors',async()=>{
 const {productClient}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 const api=productClient('https://customer.test','https://customer.test','browser');
 const session={mode:'browser'};
 const originalFetch=global.fetch;
 const fixture=(body,status=200)=>{
  global.fetch=async()=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}});
 };
 const p={parcelPolicyVersion:null,parcelPolicyReturnReasons:null,id:1,customerPersonId:7,pickupAreaId:1,pickupAddress:'كريتر',dropoffAreaId:2,dropoffAddress:'المنصورة',recipientName:'أحمد',parcelDescription:'وثائق',status:'requested',quoteMinor:null,quoteCurrency:null,operatorNote:'',revision:1,createdAt:'2026-12-19T00:00:00Z',updatedAt:'2026-12-19T00:00:00Z',pickupLatitude:null,pickupLongitude:null,dropoffLatitude:null,dropoffLongitude:null};
 try{
  fixture([p]);
  assert.deepEqual(await api.customerParcels(session),[p]);
  const intent={pickupAreaId:1,pickupAddress:'كريتر',dropoffAreaId:2,dropoffAddress:'المنصورة',recipientName:'أحمد',parcelDescription:'وثائق',pickupLatitude:15.35,pickupLongitude:44.2,dropoffLatitude:15.36,dropoffLongitude:44.21};
  const created={...p,pickupLatitude:intent.pickupLatitude,pickupLongitude:intent.pickupLongitude,dropoffLatitude:intent.dropoffLatitude,dropoffLongitude:intent.dropoffLongitude};
  fixture(created,201);
  assert.deepEqual(await api.createParcelRequest(session,intent),created);
  fixture(p,201);
  await assert.rejects(api.createParcelRequest(session,intent),rejected(503));
  fixture({...created,dropoffLongitude:0},201);
  await assert.rejects(api.createParcelRequest(session,intent),rejected(503));
  const requestId='13200000-0000-4000-8000-000000000001';
  let attempts=0;
  global.fetch=async request=>{
   attempts++;
   assert.deepEqual(await request.json(),{...intent,requestId});
   return new Response(JSON.stringify(created),{status:201,headers:{'Content-Type':'application/json'}});
  };
  for(const invalid of ['bad','00000000-0000-0000-0000-000000000000']){
   await assert.rejects(api.createParcelRequest(session,{...intent,requestId:invalid}),rejected(400));
  }
  const {pickupLatitude,...missingPickupLatitude}=intent;
  const {dropoffLongitude,...missingDropoffLongitude}=intent;
  for(const invalid of [
   missingPickupLatitude,
   missingDropoffLongitude,
   {...intent,pickupLatitude:null},
   {...intent,dropoffLongitude:null},
   {...intent,pickupLatitude:91},
   {...intent,dropoffLongitude:181},
   {...intent,pickupLatitude:Number.POSITIVE_INFINITY},
  ]) await assert.rejects(api.createParcelRequest(session,invalid),rejected(400));
  assert.equal(attempts,0);
  assert.deepEqual(await api.createParcelRequest(session,{...intent,requestId}),created);
  assert.equal(attempts,1);
  global.fetch=async request=>{
   assert.equal(request.method,'GET');
   assert.equal(new URL(request.url).pathname,'/logistics/parcels/submissions/'+requestId);
   return new Response(JSON.stringify(p),{status:200,headers:{'Content-Type':'application/json'}});
  };
  assert.deepEqual(await api.getParcelSubmission(session,requestId),p);
  fixture({code:'not_found'},404);
  assert.equal(await api.getParcelSubmission(session,requestId),null);
  fixture({code:'unavailable'},503);
  await assert.rejects(api.getParcelSubmission(session,requestId),rejected(503));
  fixture({...p,revision:0});
  await assert.rejects(api.getParcelSubmission(session,requestId),rejected(503));
  fixture({...p,status:'cancelled',revision:2});
  assert.equal((await api.cancelCustomerParcel(session,1,{revision:1})).status,'cancelled');
  fixture([p]);
  assert.deepEqual(await api.operatorParcels(session),[p]);
  fixture({...p,status:'quoted',quoteMinor:1500,quoteCurrency:'YER',revision:2});
  assert.equal((await api.updateOperatorParcel(session,1,{revision:1,status:'quoted',quoteMinor:1500,quoteCurrency:'YER',operatorNote:''})).quoteMinor,1500);
  await assert.rejects(api.updateOperatorParcel(session,1,{revision:1,status:'quoted',operatorNote:''}),rejected(400));
  fixture([p,{...p,status:'unrecognized'}]);
  await assert.rejects(api.customerParcels(session),rejected(503));
  fixture(p);
  await assert.rejects(api.operatorParcels(session),rejected(503));
  fixture({code:'conflict'},409);
  await assert.rejects(api.cancelCustomerParcel(session,1,{revision:1}),rejected(409));
  await assert.rejects(api.updateOperatorParcel(session,1,{revision:1,status:'cancelled',operatorNote:''}),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('mobility ride operations validate shapes, classes, and transitions',async()=>{
 const {productClient}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 const api=productClient('https://customer.test','https://customer.test','browser');
 const session={mode:'browser'};
 const originalFetch=global.fetch;
 const fixture=(body,status=200)=>{
  global.fetch=async()=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}});
 };
 const ride={id:1,customerPersonId:7,captainPersonId:null,pickupAreaId:1,pickupAddress:'كريتر',dropoffAreaId:2,dropoffAddress:'المعلا',vehicleClass:'economy',status:'requested',fareMinor:null,fareCurrency:null,revision:1,createdAt:'2026-12-19T00:00:00Z',updatedAt:'2026-12-19T00:00:00Z'};
 try{
  fixture([ride]);
  assert.deepEqual(await api.customerRides(session),[ride]);
  fixture(ride,201);
  assert.deepEqual(await api.requestRide(session,{pickupAreaId:1,pickupAddress:'كريتر',dropoffAreaId:2,dropoffAddress:'المعلا',vehicleClass:'economy'}),ride);
  fixture({...ride,status:'assigned',captainPersonId:9,revision:2});
  assert.equal((await api.transitionCaptainRide(session,1,{revision:1,action:'accept'})).status,'assigned');
  fixture([ride]);
  assert.deepEqual(await api.operatorRides(session),[ride]);
  await assert.rejects(api.requestRide(session,{pickupAreaId:1,pickupAddress:'أ',dropoffAreaId:2,dropoffAddress:'ب',vehicleClass:'helicopter'}),rejected(400));
  await assert.rejects(api.transitionCaptainRide(session,1,{revision:1,action:'teleport'}),rejected(400));
  for(const read of [api.customerRides,api.captainRides,api.operatorRides]){
   fixture({code:'forbidden'},403);
   await assert.rejects(read(session),rejected(403));
   fixture(ride);
   await assert.rejects(read(session),rejected(503));
   fixture([ride,{...ride,revision:0}]);
   await assert.rejects(read(session),rejected(503));
  }
  fixture({...ride,status:'cancelled',revision:2});
  assert.equal((await api.cancelCustomerRide(session,1,{revision:1})).status,'cancelled');
  fixture({code:'conflict'},409);
  await assert.rejects(api.cancelCustomerRide(session,1,{revision:1}),rejected(409));
  const unsent=[];
  global.fetch=async request=>{unsent.push(request);throw new Error('invalid mutation was sent');};
  await assert.rejects(api.cancelCustomerRide(session,1,{revision:0}),rejected(400));
  await assert.rejects(api.transitionCaptainRide(session,0,{revision:1,action:'accept'}),rejected(400));
  assert.equal(unsent.length,0);
 }finally{global.fetch=originalFetch}
});

test('commerce and mobility readers distinguish malformed records, absent data, and owner failures', async t => {
 const api = client('browser');
 const stamp = '2026-12-19T00:00:00Z';
 const coupon = {id:1,storeId:5,code:'FIXED',title:'خصم',discountType:'fixed_minor',discountValue:20,currency:'YER',minSubtotalMinor:0,redeemedCount:0,maxRedemptions:null,fundingSource:'merchant',active:true,startsAt:null,expiresAt:null,revision:1,createdAt:stamp,updatedAt:stamp,storeName:'متجر تجريبي'};
 const ride = {id:1,customerPersonId:7,captainPersonId:9,pickupAreaId:1,pickupAddress:'أ',dropoffAreaId:2,dropoffAddress:'ب',vehicleClass:'economy',status:'assigned',fareMinor:null,fareCurrency:null,revision:2,createdAt:stamp,updatedAt:stamp};
 const parcel = {parcelPolicyVersion:null,parcelPolicyReturnReasons:null,id:1,customerPersonId:7,pickupAreaId:1,pickupAddress:'أ',dropoffAreaId:2,dropoffAddress:'ب',recipientName:'مستلم',parcelDescription:'وثائق',status:'quoted',quoteMinor:2000,quoteCurrency:'YER',operatorNote:'',revision:2,createdAt:stamp,updatedAt:stamp};
 const vehicle = {captainPersonId:9,vehicleType:'motorcycle',plateNumber:'M-12',makeModel:'Test',color:'Red',verificationState:'pending',reviewNote:'',revision:1,updatedAt:stamp,captainActive:true};
 const staff = {storeId:5,personId:42,grantedBy:7,role:'catalog',active:true,revision:1,createdAt:stamp,updatedAt:stamp,revokedAt:null};
 const cases = [
  ['coupons', () => api.operatorCoupons(browser), coupon, {
   id:[0],storeId:[0],revision:[0],code:[null,'A','A'.repeat(33)],title:[null,'','A'.repeat(81)],
   discountType:['unknown'],discountValue:[null,1.5,0],currency:[null,'yer'],minSubtotalMinor:[null,0.5,-1],
   redeemedCount:[null,0.5,-1],maxRedemptions:['2',0,0.5],fundingSource:['platform'],active:[1],
   createdAt:[null],updatedAt:[0],storeName:[null,'','A'.repeat(161)]
  }],
  ['rides', () => api.captainRides(browser), ride, {
   id:[0],customerPersonId:[0],pickupAreaId:[0],dropoffAreaId:[0],revision:[0],pickupAddress:[null],dropoffAddress:[0],
   vehicleClass:[null,'unknown'],status:[null,'unknown'],createdAt:[null],updatedAt:[0]
  }],
  ['parcels', () => api.customerParcels(browser), parcel, {
   id:[0],customerPersonId:[0],pickupAreaId:[0],dropoffAreaId:[0],revision:[0],pickupAddress:[null],dropoffAddress:[0],
   recipientName:[null],parcelDescription:[false],status:[null,'unknown'],operatorNote:[null],createdAt:[null],updatedAt:[0]
  }],
  ['vehicles', () => api.operatorVehicles(browser), vehicle, {
   captainPersonId:[0],revision:[0],vehicleType:[null,'unknown'],plateNumber:[null,'','A'.repeat(33)],
   makeModel:[null,'','A'.repeat(81)],color:[null,'','A'.repeat(41)],
   verificationState:[null,'unknown'],reviewNote:[null],updatedAt:[0],captainActive:[1]
  }],
  ['store staff', () => api.storeStaff(browser,5), staff, {
   storeId:[0],personId:[0],grantedBy:[0],revision:[0],role:[null,'owner'],active:[1],createdAt:[null],updatedAt:[0]
  }]
 ];
 try {
  for (const [name, read, validRecord, invalidFields] of cases) {
   await t.test(name, async () => {
    fixture([]); assert.deepEqual(await read(), []);
    fixture([validRecord]); assert.deepEqual(await read(), [validRecord]);
    fixture(validRecord); await assert.rejects(read(), rejected(503), 'not a collection');
    for (const malformed of [null, [], false]) {
     fixture([validRecord, malformed]); await assert.rejects(read(), rejected(503));
    }
    for (const [field, values] of Object.entries(invalidFields)) {
     for (const value of values) {
      fixture([validRecord, {...validRecord, [field]:value}]);
      await assert.rejects(read(), rejected(503), field);
     }
    }
    fixture({code:'forbidden'},403); await assert.rejects(read(), rejected(403));
    fixture({code:'unavailable'},503); await assert.rejects(read(), rejected(503));
   });
  }
  for (const couponQuote of [null, {}, {valid:1}, {valid:true,discountMinor:-1}, {valid:true,discountMinor:0,finalSubtotalMinor:1.5}]) {
   fixture(couponQuote);
   await assert.rejects(api.validateStoreCoupon(5,{code:'FIXED',subtotalMinor:100,currency:'YER'}),rejected(503));
  }
 } finally {
  global.fetch = originalFetch;
 }
});

test('commerce and mobility mutations reject invalid keys locally and never retry a conflict', async t => {
 const api = client('browser');
 const quote = {revision:1,status:'quoted',quoteMinor:100,quoteCurrency:'YER',operatorNote:''};
 const parcel = {pickupAreaId:1,pickupAddress:'أ',dropoffAreaId:2,dropoffAddress:'ب',recipientName:'مستلم',parcelDescription:'وثائق',pickupLatitude:15.35,pickupLongitude:44.2,dropoffLatitude:15.36,dropoffLongitude:44.21};
 const ride = {pickupAreaId:1,pickupAddress:'أ',dropoffAreaId:2,dropoffAddress:'ب',vehicleClass:'economy'};
 const vehicle = {revision:1,vehicleType:'car',plateNumber:'M-12',makeModel:'Test',color:'Red'};
 const coupon = {code:'FIXED',title:'خصم',discountType:'fixed_minor',discountValue:20,currency:'YER',minSubtotalMinor:0,active:true};
 const mutations = [
  ['create coupon', () => api.createStoreCoupon(browser,5,coupon), [() => api.createStoreCoupon(browser,0,coupon)]],
  ['coupon state', () => api.setStoreCouponState(browser,5,1,{revision:1,active:false}), [
   () => api.setStoreCouponState(browser,0,1,{revision:1,active:false}),
   () => api.setStoreCouponState(browser,5,0,{revision:1,active:false}),
   () => api.setStoreCouponState(browser,5,1,{revision:0,active:false})
  ]],
  ['grant staff', () => api.grantStoreStaff(browser,5,{personId:42,role:'catalog'}), [
   () => api.grantStoreStaff(browser,0,{personId:42,role:'catalog'}),
   () => api.grantStoreStaff(browser,5,{personId:0,role:'catalog'})
  ]],
  ['revoke staff', () => api.revokeStoreStaff(browser,5,42,{revision:1}), [
   () => api.revokeStoreStaff(browser,0,42,{revision:1}),
   () => api.revokeStoreStaff(browser,5,0,{revision:1})
  ]],
  ['report vehicle', () => api.upsertCaptainVehicle(browser,vehicle), [
   () => api.upsertCaptainVehicle(browser,{...vehicle,vehicleType:'invalid'}),
   () => api.upsertCaptainVehicle(browser,{...vehicle,revision:1.5}),
   () => api.upsertCaptainVehicle(browser,{...vehicle,revision:-1})
  ]],
  ['review vehicle', () => api.reviewOperatorVehicle(browser,9,{revision:2,state:'rejected',note:'راجع المستند'}), [
   () => api.reviewOperatorVehicle(browser,0,{revision:2,state:'verified',note:''}),
   () => api.reviewOperatorVehicle(browser,9,{revision:0,state:'verified',note:''}),
   () => api.reviewOperatorVehicle(browser,9,{revision:2,state:'pending',note:''})
  ]],
  ['submit parcel', () => api.createParcelRequest(browser,parcel), [
   () => api.createParcelRequest(browser,{...parcel,pickupAreaId:0}),
   () => api.createParcelRequest(browser,{...parcel,dropoffAreaId:0}),
   () => api.createParcelRequest(browser,{...parcel,pickupLatitude:null}),
   () => api.createParcelRequest(browser,{...parcel,dropoffLongitude:undefined})
  ]],
  ['quote parcel', () => api.updateOperatorParcel(browser,1,quote), [
   () => api.updateOperatorParcel(browser,0,quote),
   () => api.updateOperatorParcel(browser,1,{...quote,revision:0}),
   () => api.updateOperatorParcel(browser,1,{...quote,quoteMinor:null}),
   () => api.updateOperatorParcel(browser,1,{...quote,quoteCurrency:''})
  ]],
  ['request ride', () => api.requestRide(browser,ride), [
   () => api.requestRide(browser,{...ride,pickupAreaId:0}),
   () => api.requestRide(browser,{...ride,dropoffAreaId:0})
  ]],
  ['transition ride', () => api.transitionCaptainRide(browser,1,{revision:2,action:'start'}), [
   () => api.transitionCaptainRide(browser,1,{revision:0,action:'start'})
  ]]
 ];
 try {
  for (const [name, submit, invalid] of mutations) {
   await t.test(name, async () => {
    const requests = fixture({code:'conflict'},409);
    for (const invalidSubmit of invalid) await assert.rejects(invalidSubmit(),rejected(400));
    assert.equal(requests.length,0,'invalid mutation reached transport');
    await assert.rejects(submit(),rejected(409));
    assert.equal(requests.length,1,'a rejected mutation should never be replayed');
   });
  }
 } finally {
  global.fetch = originalFetch;
 }
});

test('parcel and ride receipts reject incomplete or imprecise prices without discarding free or unquoted records', async t => {
 const api = client('browser');
 const at = '2026-12-19T00:00:00Z';
 const base = {id:7,customerPersonId:3,pickupAreaId:1,pickupAddress:'A',dropoffAreaId:2,dropoffAddress:'B',revision:2,createdAt:at,updatedAt:at};
 const parcel = {...base,parcelPolicyVersion:null,parcelPolicyReturnReasons:null,recipientName:'Synthetic',parcelDescription:'Fixture',operatorNote:'',status:'requested'};
 const ride = {...base,vehicleClass:'economy',status:'requested'};
 const readbacks = [
  ['parcel quote', parcel, 'quoteMinor', 'quoteCurrency', api.customerParcels],
  ['ride fare', ride, 'fareMinor', 'fareCurrency', api.customerRides]
 ];
 try {
  for (const [name, row, minor, currency, read] of readbacks) {
   await t.test(name, async () => {
    for (const fields of [{}, {[minor]:null,[currency]:null}, {[minor]:0,[currency]:'YER'}, {[minor]:Number.MAX_SAFE_INTEGER,[currency]:'YER'}]) {
     fixture([{...row,...fields}]);
     assert.deepEqual(await read(browser),[{...row,...fields}]);
    }
    for (const fields of [
     {[minor]:0}, {[currency]:'YER'}, {[minor]:-1,[currency]:'YER'}, {[minor]:1.5,[currency]:'YER'},
     {[minor]:Number.MAX_SAFE_INTEGER+1,[currency]:'YER'}, {[minor]:100,[currency]:'yer'}, {[minor]:100,[currency]:'YER\n'}, {[minor]:'100',[currency]:'YER'}
    ]) {
     fixture([{...row,...fields}]);
     await assert.rejects(read(browser),rejected(503));
    }
   });
  }
  const key = '13200000-0000-4000-8000-000000000001';
  fixture({...parcel,status:'quoted',quoteMinor:0});
  await assert.rejects(api.getParcelSubmission(browser,key),rejected(503));
  fixture({...parcel,status:'quoted'});
  await assert.rejects(api.getParcelSubmission(browser,key),rejected(503));
 } finally {
  global.fetch = originalFetch;
 }
});

test('parcel and ride commands reject successful replies about the wrong record', async t => {
 const api = client('browser');
 const at = '2026-12-19T00:00:00Z';
 const base = {id:7,customerPersonId:3,pickupAreaId:1,pickupAddress:'A',dropoffAreaId:2,dropoffAddress:'B',revision:2,createdAt:at,updatedAt:at};
 const parcel = {...base,parcelPolicyVersion:null,parcelPolicyReturnReasons:null,recipientName:'Synthetic',parcelDescription:'Fixture',operatorNote:'',status:'cancelled'};
 const ride = {...base,vehicleClass:'economy',status:'cancelled'};
 const cases = [
  ['Customer cancels parcel', parcel, () => api.cancelCustomerParcel(browser,7,{revision:1})],
  ['Operator quotes parcel', {...parcel,status:'quoted',quoteMinor:0,quoteCurrency:'YER'}, () => api.updateOperatorParcel(browser,7,{revision:1,status:'quoted',quoteMinor:0,quoteCurrency:'YER',operatorNote:''})],
  ['Customer cancels ride', ride, () => api.cancelCustomerRide(browser,7,{revision:1})],
  ['Captain accepts ride', {...ride,status:'assigned',captainPersonId:9}, () => api.transitionCaptainRide(browser,7,{revision:1,action:'accept'})],
  ['Captain accepts parcel', {...parcel,status:'accepted',captainPersonId:9}, () => api.transitionCaptainParcel(browser,7,{revision:1,action:'accept'})]
 ];
 try {
  for (const [name, expected, command] of cases) {
   await t.test(name, async () => {
    const requests = fixture({...expected,id:8});
    await assert.rejects(command(),rejected(503));
    assert.equal(requests.length,1,'unexpected receipt must not replay a write');
    fixture(expected);
    assert.deepEqual(await command(),expected);
   });
  }
 } finally {
  global.fetch = originalFetch;
 }
});

test('content banner operations validate target routes, shapes, and receipt ids', async () => {
 const api = client('browser');
 const at = '2026-12-19T00:00:00Z';
 const valid = {
  id: 3, title: 'عروض نهاية الأسبوع', subtitle: 'توصيل سريع', ctaLabel: 'تصفح الآن',
  targetRoute: 'browse', tone: 'highlight', status: 'published', sortOrder: 10,
  revision: 1, createdAt: at, updatedAt: at,
 };
 try {
  fixture([valid]);
  assert.deepEqual(await api.publishedBanners(), [valid]);
  fixture([{...valid, targetRoute: 'https://evil.example'}]);
  await assert.rejects(api.publishedBanners(), rejected(503));
  const reqs = fixture(valid);
  await assert.rejects(api.createOperatorBanner(browser, {...valid, targetRoute: 'javascript:alert(1)'}), rejected(400));
  assert.equal(reqs.length, 0);
  fixture({...valid, id: 99});
  await assert.rejects(api.updateOperatorBanner(browser, 3, {
   revision: 1, title: valid.title, subtitle: valid.subtitle, ctaLabel: valid.ctaLabel,
   targetRoute: 'store:5', tone: 'accent', status: 'archived', sortOrder: 20,
  }), rejected(503));
  fixture({...valid, revision: 2, status: 'archived'});
  const updated = await api.updateOperatorBanner(browser, 3, {
   revision: 1, title: valid.title, subtitle: valid.subtitle, ctaLabel: valid.ctaLabel,
   targetRoute: 'store:5', tone: 'accent', status: 'archived', sortOrder: 20,
  });
  assert.equal(updated.status, 'archived');
 } finally {
  global.fetch = originalFetch;
 }
});

test('COD custody endpoints validate inputs, receipts, and handover states', async () => {
 try {
  const api = client('browser');
  const reqId = '11111111-1111-4111-8111-111111111111';
  const collected = {
   orderId: 5,
   captainPersonId: 9,
   storeId: 2,
   currency: 'YER',
   amountMinor: 2500,
   status: 'collected',
   collectEntryId: 41,
   collectedAt: '2026-12-19T12:00:00Z',
   handoverEntryId: null,
   handedOverAt: null,
  };
  const handed = {
   ...collected,
   status: 'handed_over',
   handoverEntryId: 42,
   handedOverAt: '2026-12-19T14:00:00Z',
  };
  const reqs = fixture(collected);
  await assert.rejects(api.recordCaptainCodCollection(browser, 0, reqId), rejected(400));
  await assert.rejects(api.recordCaptainCodCollection(browser, 5, 'bad-uuid'), rejected(400));
  assert.equal(reqs.length, 0);
  assert.deepEqual(await api.recordCaptainCodCollection(browser, 5, reqId), collected);
  fixture({ balances: [{ currency: 'YER', balanceMinor: 2500 }], pendingOrders: [{ orderId: 6, storeId: 2, currency: 'YER', totalMinor: 1200 }], records: [collected] });
  const summary = await api.captainCodCustody(browser);
  assert.equal(summary.balances[0].balanceMinor, 2500);
  assert.equal(summary.pendingOrders[0].orderId, 6);
  const retained = { ...collected, collectionMode: 'retain' };
  const coverage = [{ currency: 'YER', availableMinor: 250, reservedMinor: 500 }];
  fixture({ balances: [], pendingOrders: [], records: [retained], coverage });
  const covered = await api.captainCodCustody(browser);
  assert.deepEqual(covered.coverage, coverage);
  assert.equal(covered.records[0].collectionMode, 'retain');
  for (const invalid of [
   { ...coverage[0], availableMinor: -1 },
   { ...coverage[0], reservedMinor: 1.5 },
  ]) {
   fixture({ balances: [], pendingOrders: [], records: [], coverage: [invalid] });
   await assert.rejects(api.captainCodCustody(browser), rejected(503));
  }
  fixture({ balances: [], pendingOrders: [], records: [], coverage: [...coverage, ...coverage] });
  await assert.rejects(api.captainCodCustody(browser), rejected(503));
  fixture({ ...retained, status: 'handed_over', handoverEntryId: 42, handedOverAt: handed.handedOverAt });
  await assert.rejects(api.recordCaptainCodCollection(browser, 5, reqId), rejected(503));
  fixture({ ...collected, handoverEntryId: 42 });
  await assert.rejects(api.recordCaptainCodCollection(browser, 5, reqId), rejected(503));
  fixture([collected]);
  assert.equal((await api.operatorCodCustody(browser)).length, 1);
  fixture(collected);
  await assert.rejects(api.settleOperatorCodHandover(browser, 5, reqId), rejected(503));
  fixture(handed);
  assert.equal((await api.settleOperatorCodHandover(browser, 5, reqId)).status, 'handed_over');
 } finally {
  global.fetch = originalFetch;
 }
});

test('catalog search validates scope and preserves server ranking',async()=>{
 try{
  const row={id:11,storeId:7,title:'أرز',unit:'كيلو',priceMinor:250,currency:'YER',stockQty:3};
  let requests=fixture([row,{...row,id:12,title:'كيس أرز'}]);
  const api=client('browser');
  assert.deepEqual((await api.searchStoreOffers(7,'ارز')).map(x=>x.id),[11,12]);
  assert.equal(new URL(requests[0].url).searchParams.get('q'),'ارز');
  assert.equal(new URL(requests[0].url).searchParams.get('includePickupStock'),'true');
  await assert.rejects(api.searchStoreOffers(0,'a'),rejected(400));
  await assert.rejects(api.searchStoreOffers(7,'x'.repeat(121)),rejected(400));
  assert.equal(requests.length,1);
  fixture([{...row,storeId:8}]);await assert.rejects(api.searchStoreOffers(7,'ارز'),rejected(503));
  fixture([row,row]);await assert.rejects(api.searchStoreOffers(7,'ارز'),rejected(503));
  fixture({},503);await assert.rejects(api.searchStoreOffers(7,'ارز'),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('public catalogue validates optional managed category metadata',async()=>{
 try{
  const api=client('browser');
  const row={id:11,storeId:7,title:'منتج',unit:'قطعة',priceMinor:250,currency:'YER',stockQty:3};
  const category={id:9,nameAr:'ألبان',nameEn:'Dairy',aliases:['حليب'],parentId:null,sortOrder:0,icon:'grid'};
  fixture([{...row,category}]);
  assert.deepEqual((await api.searchStoreOffers(7,'حليب'))[0].category,category);
  for(const invalid of [null,{...category,id:0},{...category,aliases:['a']},
   {...category,aliases:Array(9).fill('حليب')},{...category,extra:true},{...category,nameAr:''}]){
   fixture([{...row,category:invalid}]);
   await assert.rejects(api.searchStoreOffers(7,'حليب'),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('catalogue pages enforce cursor, size and Store scope',async()=>{
 try{
  const row={id:11,storeId:7,title:'أرز',unit:'كيلو',priceMinor:250,currency:'YER',stockQty:3};
  const api=client('browser');
  let requests=fixture([row,{...row,id:12}]);
  assert.deepEqual((await api.cataloguePage(7,10)).map(x=>x.id),[11,12]);
  assert.equal(new URL(requests[0].url).searchParams.get('afterId'),'10');
  await assert.rejects(api.cataloguePage(7,-1),rejected(400));
  await assert.rejects(api.cataloguePage(0,0),rejected(400));
  for(const rows of [[row],[{...row,storeId:8,id:12}],[{...row,id:12},{...row,id:12}],
    Array.from({length:25},(_,i)=>({...row,id:i+12}))]){
   fixture(rows);await assert.rejects(api.cataloguePage(7,11),rejected(503));
  }
  fixture([]);assert.deepEqual(await api.cataloguePage(7,12),[]);
 }finally{global.fetch=originalFetch}
});

test('catalogue lookup accepts only requested, ordered offers from the Store',async()=>{
 try{
  const row={id:11,storeId:7,title:'أرز',unit:'كيلو',priceMinor:250,currency:'YER',stockQty:3};
  const api=client('browser'),requests=fixture([row]);
  assert.deepEqual((await api.catalogueLookup(7,[11,14])).map(x=>x.id),[11]);
  assert.equal(new URL(requests[0].url).searchParams.get('itemIds'),'11,14');
  for(const ids of [[],[0],[11,11],Array.from({length:51},(_,i)=>i+1)])
   await assert.rejects(api.catalogueLookup(7,ids),rejected(400));
  for(const rows of [[{...row,storeId:8}],[{...row,id:12}],[row,row]]){
   fixture(rows);await assert.rejects(api.catalogueLookup(7,[11,14]),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('catalog stock signals are validated against current owner quantities',async()=>{
 try{
  const item={id:11,storeId:7,title:'أرز',unit:'كيلو',priceMinor:250,currency:'YER',stockQty:0,available:true,revision:'1'};
  const api=client('native');
  fixture([{...item,stockAttention:'empty'}]);
  assert.equal((await api.items(native,7))[0].stockAttention,'empty');
  fixture([{...item,stockQty:3,stockAttention:'low'}]);
  assert.equal((await api.items(native,7))[0].stockAttention,'low');
  for(const invalid of [{...item,stockAttention:'low'},{...item,available:false,stockAttention:'empty'},
   {...item,stockQty:4,stockAttention:'low'},{...item,stockAttention:'unknown'}]){
   fixture([invalid]);await assert.rejects(api.items(native,7),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('basket budget preview checks scope inputs and exact returned arithmetic',async()=>{
 try{
  const body={currency:'YER',budgetMinor:600,items:[{itemId:11,quantity:2}]};
  const result={currency:'YER',subtotalMinor:500,remainingMinor:100,
   items:[{itemId:11,quantity:2,title:'أرز',unit:'كيلو',priceMinor:250}]};
  let requests=fixture(result);
  const api=client('browser');
  assert.deepEqual(await api.previewStoreBudget(7,body),result);
  assert.equal(new URL(requests[0].url).pathname,'/public/stores/7/basket-budget-preview');
  assert.deepEqual(await requests[0].json(),body);
  await assert.rejects(api.previewStoreBudget(0,body),rejected(400));
  await assert.rejects(api.previewStoreBudget(7,{...body,items:[...body.items,...body.items]}),rejected(400));
  assert.equal(requests.length,1);
  for(const bad of [{...result,remainingMinor:101},{...result,currency:'USD'},
   {...result,items:[{...result.items[0],itemId:12}]},{...result,subtotalMinor:499}]){
   fixture(bad);await assert.rejects(api.previewStoreBudget(7,body),rejected(503));
  }
  fixture({},409);await assert.rejects(api.previewStoreBudget(7,body),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('Captain offers reject private fields and retain assigned receipts', async () => {
 const api=client('browser'), stamp='2026-12-19T00:00:00Z';
 const base={id:1,revision:1,pickupAreaId:1,dropoffAreaId:2,pickupAreaName:'منطقة أ',dropoffAreaName:null,createdAt:stamp,updatedAt:stamp};
 const ride={...base,status:'requested',vehicleClass:'economy'};
 const parcel={...base,status:'quoted',quoteMinor:0,quoteCurrency:'YER'};
 const originalFetch=global.fetch;
 const fixture=body=>{global.fetch=async()=>new Response(JSON.stringify(body),{status:200,headers:{'Content-Type':'application/json'}})};
 try {
  for(const [read,offer] of [[api.captainRides,ride],[api.captainParcels,parcel]]){
   fixture([offer]); assert.deepEqual(await read({mode:'browser'}),[offer]);
   for(const extra of [{pickupAddress:'عنوان خاص'},{customerPersonId:7},{operatorNote:'خاص'}]){
    fixture([{...offer,...extra}]); await assert.rejects(read({mode:'browser'}),rejected(503));
   }
   for(const change of [{revision:0},{pickupAreaName:undefined},{dropoffAreaId:0}]){
    fixture([{...offer,...change}]); await assert.rejects(read({mode:'browser'}),rejected(503));
   }
  }
  fixture([{...parcel,quoteMinor:null}]); await assert.rejects(api.captainParcels({mode:'browser'}),rejected(503));
 } finally {global.fetch=originalFetch}
});

test('Ride request identity and readback reject invalid IDs and preserve owner outcomes',async()=>{
 const api=client('browser'), session={mode:'browser'}, id='13300000-0000-4000-8000-000000000001';
 const ride={id:1,customerPersonId:7,captainPersonId:null,pickupAreaId:1,pickupAddress:'أ',dropoffAreaId:2,dropoffAddress:'ب',vehicleClass:'economy',status:'requested',fareMinor:null,fareCurrency:null,revision:1,createdAt:'2026-12-19T00:00:00Z',updatedAt:'2026-12-19T00:00:00Z'};
 const input={requestId:id,pickupAreaId:1,pickupAddress:'أ',dropoffAreaId:2,dropoffAddress:'ب',vehicleClass:'economy'};
 const originalFetch=global.fetch;
 const fixture=(body,status=200)=>{global.fetch=async()=>new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}})};
 try {
  fixture(ride,201); assert.deepEqual(await api.requestRide(session,input),ride);
  fixture(ride); assert.deepEqual(await api.getRideSubmission(session,id),ride);
  fixture({},404); assert.equal(await api.getRideSubmission(session,id),null);
  fixture({},409); await assert.rejects(api.requestRide(session,input),rejected(409));
  fixture({},503); await assert.rejects(api.getRideSubmission(session,id),rejected(503));
  let calls=0; global.fetch=async()=>{calls++;throw new Error('unexpected request')};
  await assert.rejects(api.getRideSubmission(session,'00000000-0000-0000-0000-000000000000'),rejected(400));
  await assert.rejects(api.requestRide(session,{...input,requestId:'invalid'}),rejected(400));
  assert.equal(calls,0);
 }finally{global.fetch=originalFetch}
});

test('ledger entry reconciliation validates exact totals, status and scope',async()=>{
 const result={entryId:7,currency:'YER',debitMinor:'18014398509481982',creditMinor:'18014398509481982',
  postingCount:'4',currencyMismatchCount:'0',status:'balanced'};
 try{
  const requests=fixture(result);
  assert.deepEqual(await client('native').operatorLedgerEntryReconciliation(native,7),result);
  assert.equal(new URL(requests[0].url).pathname,'/operator/ledger/entries/7/reconciliation');
  for(const bad of [{...result,entryId:8},{...result,creditMinor:'1'},{...result,debitMinor:'01'},
   {...result,currencyMismatchCount:'5'},{...result,status:'missing_postings'}]){
   fixture(bad);await assert.rejects(client('native').operatorLedgerEntryReconciliation(native,7),rejected(503));
  }
  for(const change of [
   {creditMinor:'1',status:'unbalanced'},
   {debitMinor:'0',creditMinor:'0',postingCount:'0',status:'missing_postings'},
   {currencyMismatchCount:'1',status:'currency_mismatch'}
  ]){
   const row={...result,...change};fixture(row);
   assert.deepEqual(await client('native').operatorLedgerEntryReconciliation(native,7),row);
  }
 }finally{global.fetch=originalFetch}
});

test('purchase cancellation validates scope and rejects malformed receipts',async()=>{
 const api=client('browser');
 const id='12345678-1234-4234-8234-123456789012';
 const stock='12345678-1234-4234-8234-123456789013';
 const request='12345678-1234-4234-8234-123456789014';
 const input={requestId:request,stockId:stock,quantity:2};
 const receipt={requestId:request,stockId:stock,orderId:id,cancelled:2,recordedAt:'2026-12-20T00:00:00Z'};
 try{
  const calls=fixture(receipt);
  assert.deepEqual(await api.cancelPurchaseOrder(browser,5,7,id,input),receipt);
  assert.equal(new URL(calls[0].url).pathname,'/stores/5/items/7/purchase-orders/'+id+'/cancel');
  for(const invalid of [{...receipt,stockId:id},{...receipt,orderId:stock},{...receipt,cancelled:0},{...receipt,recordedAt:'invalid'}]){
   fixture(invalid);await assert.rejects(api.cancelPurchaseOrder(browser,5,7,id,input),rejected(503));
  }
  const blocked=fixture(receipt);
  await assert.rejects(api.cancelPurchaseOrder(browser,5,7,id,{...input,requestId:'bad'}),rejected(400));
  assert.equal(blocked.length,0);
 }finally{global.fetch=originalFetch}
});

test('purchase batch readback validates cancelled quantities',async()=>{
 const id='11111111-1111-4111-8111-111111111111';
 const line={orderId:id,stockId:id,itemId:7,quantity:5,received:2,cancelled:3,unit:'قطعة'};
 const batch={id,requestId:id,storeId:7,supplierId:id,supplier:'مورد',lines:[line]};
 try{
  const api=client('browser');
  fixture([batch]);assert.deepEqual(await api.purchaseBatches(browser,7),[batch]);
  for(const cancelled of [undefined,-1,0.5,4]){
   fixture([{...batch,lines:[{...line,cancelled}]}]);
   await assert.rejects(api.purchaseBatches(browser,7),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('purchase delivery rejection validates intent and scoped receipts',async()=>{
 const id='11111111-1111-4111-8111-111111111111';
 const input={requestId:id,stockId:id,quantity:2,reference:'شحنة',reason:'تالف'};
 const receipt={...input,orderId:id,recordedAt:'2026-12-20T00:00:00Z'};
 try{
  const api=client('browser'),requests=fixture(receipt);
  await assert.rejects(api.rejectPurchaseDelivery(browser,7,8,id,{...input,reason:' '}),rejected(400));
  assert.equal(requests.length,0);
  assert.deepEqual(await api.rejectPurchaseDelivery(browser,7,8,id,input),receipt);
  fixture([receipt]);assert.deepEqual(await api.purchaseDeliveryRejections(browser,7,8,id),[receipt]);
  fixture([{...receipt,orderId:'22222222-2222-4222-8222-222222222222'}]);
  await assert.rejects(api.purchaseDeliveryRejections(browser,7,8,id),rejected(503));
  fixture({...receipt,quantity:3});
  await assert.rejects(api.rejectPurchaseDelivery(browser,7,8,id,input),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('coupon schedule correction rejects malformed and mismatched responses',async()=>{
 const coupon={id:3,storeId:7,code:'SAVE10',title:'خصم',discountType:'percent_bps',discountValue:1000,
  currency:null,minSubtotalMinor:0,maxRedemptions:null,redeemedCount:0,fundingSource:'merchant',active:true,
  startsAt:null,expiresAt:'2090-12-30T21:00:00Z',revision:2,createdAt:'2026-01-01T00:00:00Z',updatedAt:'2026-01-01T00:00:00Z'};
 const input={revision:1,startsAt:null,expiresAt:coupon.expiresAt};
 try{
  const api=client('browser'),requests=fixture(coupon);
  await assert.rejects(api.setStoreCouponSchedule(browser,7,3,{...input,expiresAt:'invalid'}),rejected(400));
  assert.equal(requests.length,0);
  assert.deepEqual(await api.setStoreCouponSchedule(browser,7,3,input),coupon);
  fixture({...coupon,revision:3});
  await assert.rejects(api.setStoreCouponSchedule(browser,7,3,input),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('purchase lot search validates scope, code and pagination results', async () => {
 try {
  const lot = {
   requestId:'11111111-1111-4111-8111-111111111111',
   orderId:'22222222-2222-4222-8222-222222222222',
   stockId:'33333333-3333-4333-8333-333333333333',
   itemId:7,lotCode:'LOT-1',expiresOn:null,quantity:2,reference:'delivery-1',
   branchId:null,recordedAt:'2028-01-01T00:00:00Z',
  };
  const requests=fixture([lot]);
  assert.deepEqual(await client('native').searchPurchaseLots(native,4,'LOT-1'),[lot]);
  assert.equal(new URL(requests[0].url).searchParams.get('lotCode'),'LOT-1');
  await assert.rejects(client('native').searchPurchaseLots(native,4,' LOT-1'),rejected(400));
  assert.equal(requests.length,1);
  fixture([{...lot,lotCode:'OTHER'}]);
  await assert.rejects(client('native').searchPurchaseLots(native,4,'LOT-1'),rejected(503));
  fixture([lot,lot]);
  await assert.rejects(client('native').searchPurchaseLots(native,4,'LOT-1'),rejected(503));
  fixture([lot]);
  await assert.rejects(client('native').searchPurchaseLots(native,4,'LOT-1',lot.requestId),rejected(503));
 } finally {global.fetch=originalFetch}
});

test('stock lot adjustment validates intent and rejects mismatched receipts', async () => {
 try {
  const input={
   requestId:'11111111-1111-4111-8111-111111111111',
   stockId:'22222222-2222-4222-8222-222222222222',
   lotId:'33333333-3333-4333-8333-333333333333',
   expectedQuantity:4,quantity:2,reason:'damaged',
  };
  const receipt={requestId:input.requestId,storeId:4,itemId:7,stockId:input.stockId,
   lotId:input.lotId,quantity:2,remaining:2,reason:'damaged'};
  const requests=fixture(receipt);
  assert.deepEqual(await client('native').adjustStockLot(native,4,7,input),receipt);
  await assert.rejects(client('native').adjustStockLot(native,4,7,{...input,quantity:5}),rejected(400));
  assert.equal(requests.length,1);
  fixture({...receipt,remaining:3});
  await assert.rejects(client('native').adjustStockLot(native,4,7,input),rejected(503));
  fixture([{id:input.requestId,lotId:input.lotId,stockId:input.stockId,branchId:null,
   code:'LOT',expiresOn:'2028-02-29',unit:'piece',quantity:4}]);
  assert.equal((await client('native').stockLotBalances(native,4,7)).length,1);
  fixture([{id:input.requestId,lotId:input.lotId,stockId:input.stockId,branchId:null,
   code:'LOT',expiresOn:'2028-02-30',unit:'piece',quantity:4}]);
  await assert.rejects(client('native').stockLotBalances(native,4,7),rejected(503));
 } finally {global.fetch=originalFetch}
});

test('marketing validates store scope, consent and result periods',async()=>{
 try{
  const api=client('browser');
  const campaign={id:4,storeId:7,couponId:9,title:'حملة',startsAt:'2026-12-20T00:00:00Z',endsAt:'2026-12-27T00:00:00Z',enabled:true,platformOptIn:true,featured:false,revision:1};
  let requests=fixture([campaign]);
  assert.deepEqual(await api.storeCampaigns(browser,7),[campaign]);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/marketing/campaigns');
  fixture([{...campaign,storeId:8}]);
  await assert.rejects(api.storeCampaigns(browser,7),rejected(503));
  fixture([{...campaign,platformOptIn:false,featured:true}]);
  await assert.rejects(api.storeCampaigns(browser,7),rejected(503));
  requests=fixture({...campaign,revision:2,enabled:false});
  assert.equal((await api.setStoreCampaign(browser,7,4,{revision:1,enabled:false,platformOptIn:true})).revision,2);
  assert.deepEqual(await requests[0].json(),{revision:1,enabled:false,platformOptIn:true});
  fixture({from:'2026-12-20T00:00:00Z',until:'2026-12-27T00:00:00Z',days:7,rows:[]});
  assert.equal((await api.storeMarketingResults(browser,7,7)).days,7);
  await assert.rejects(api.storeMarketingResults(browser,7,30),rejected(503));
  const row={campaignId:4,currency:'YER',completedOrders:2,salesMinor:800,discountMinor:200,settledOrders:1,settledMinor:400,refundedOrders:1,refundMinor:100,linkedOrders:3,returningCustomers:1,platformRevenueMinor:null};
  const report={from:'2026-12-20T00:00:00Z',until:'2026-12-27T00:00:00Z',days:7,rows:[row]};
  fixture(report);
  assert.deepEqual(await api.storeMarketingResults(browser,7,7),report);
  for(const invalid of [{refundMinor:401},{settledMinor:801},{settledOrders:3},{refundedOrders:2},{refundMinor:undefined},{refundedOrders:0},{linkedOrders:-1},{returningCustomers:3},{platformRevenueMinor:1}]){
   fixture({...report,rows:[{...row,...invalid}]});
   await assert.rejects(api.storeMarketingResults(browser,7,7),rejected(503));
  }
  fixture({...report,rows:[{...row,platformRevenueMinor:15}]});
  assert.equal((await api.operatorMarketingResults(browser,7)).rows[0].platformRevenueMinor,15);
  fixture({...report,rows:[{...row,platformRevenueMinor:401}]});
  await assert.rejects(api.operatorMarketingResults(browser,7),rejected(503));
  fixture([{...campaign,storeName:'متجر',eligibleNow:true,platformOptIn:false}]);
  await assert.rejects(api.operatorCampaigns(browser),rejected(503));
  const card={id:4,storeId:7,storeName:'متجر',title:'حملة',code:'SAVE10',endsAt:'2026-12-27T00:00:00Z'};
  fixture([card]);
  assert.equal((await api.featuredCampaigns())[0].code,'SAVE10');
  for(const endsAt of [undefined,'invalid',null]){
   fixture([{...card,endsAt}]);
   await assert.rejects(api.featuredCampaigns(),rejected(503));
  }
  fixture([{...card,storeId:8}]);
  await assert.rejects(api.publicStoreCampaigns(7),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('operator order monitor validates filters, page boundaries and privacy',async()=>{
 const api=client('browser');
 const row={id:42,storeId:7,storeName:'متجر',status:'ready',currency:'YER',totalMinor:500,revision:'3',
  createdAt:'2026-12-20T10:00:00Z',handoverMethod:'delivery',deliverySource:'bthwani',deliveryStage:'assigned',captainId:9,paymentStatus:'held'};
 try{
  const requests=fixture({items:[row],more:false});
  assert.deepEqual(await api.operatorOrderMonitor(browser,{orderId:42,stage:'all'}),{items:[row],more:false});
  assert.match(requests[0].url,/orderId=42/);
  for(const bad of [
   {items:[{...row,customerName:'private'}],more:false},
   {items:[{...row,deliveryStage:'unknown'}],more:false},
   {items:[{...row,totalMinor:-1}],more:false},
   {items:[row,row],more:false},{items:[row],more:true},
  ]){
   fixture(bad);await assert.rejects(api.operatorOrderMonitor(browser),rejected(503));
  }
  fixture({items:[row],more:false});
  await assert.rejects(api.operatorOrderMonitor(browser,{storeId:8}),rejected(503));
  const blocked=fixture({});
  await assert.rejects(api.operatorOrderMonitor(browser,{before:0}),rejected(400));
  assert.equal(blocked.length,0);
  fixture({},403);await assert.rejects(api.operatorOrderMonitor(browser),rejected(403));
 }finally{global.fetch=originalFetch}
});

test('Operator order items reject foreign, malformed and excessive snapshots',async()=>{
 const api=client('browser');
 const item={itemId:7,title:'ماء',unit:'حبة',unitPriceMinor:0,quantity:2,lineTotalMinor:0};
 try{
  const requests=fixture({orderId:42,items:[item]});
  assert.deepEqual(await api.operatorOrderItems(browser,42),{orderId:42,items:[item]});
  assert.match(requests[0].url,/\/operator\/orders\/42\/items$/);
  for(const bad of [
   {orderId:43,items:[item]},{orderId:42,items:[]},{orderId:42,items:[item,item]},
   {orderId:42,items:[{...item,customerName:'private'}]},
   {orderId:42,items:[{...item,quantity:0}]},
   {orderId:42,items:Array(51).fill(item)},
  ]){
   fixture(bad);await assert.rejects(api.operatorOrderItems(browser,42),rejected(503));
  }
  const blocked=fixture({});
  await assert.rejects(api.operatorOrderItems(browser,0),rejected(400));
  assert.equal(blocked.length,0);
  fixture({},403);await assert.rejects(api.operatorOrderItems(browser,42),rejected(403));
 }finally{global.fetch=originalFetch}
});

test('shared catalogue responses bind the page cursor, scope, identity and exact command',async()=>{
 const api=client('browser'), rid='12345678-abcd-4000-8000-123456789abc';
 const variant={productId:4,variantId:9,title:'Synthetic',brand:'Brand',label:'Pack',revision:'1',scopeStoreId:null,gtin:'',attributes:{size:2}};
 const privateVariant={...variant,scopeStoreId:7};
 const proposal={id:14,storeId:7,storeName:'Store',categoryId:4,scope:'shared',title:'Synthetic',brand:'Brand',label:'Pack',attributes:{size:2},gtin:'',state:'pending',note:'',promotionVariants:null,promotionImages:null,variant:null};
 const input={requestId:rid,categoryId:4,scope:'shared',title:proposal.title,brand:proposal.brand,label:proposal.label,gtin:'',attributes:proposal.attributes};
 const promotion={...proposal,promotionVariants:[privateVariant],promotionImages:[{variantId:9,digest:''}]};
 const offer={requestId:rid,variantId:9,unit:'قطعة',priceMinor:0,currency:'YER',stockQty:0,available:true};
 const receipt={storeId:7,requestId:rid,variantId:9,itemId:12};
 const legacy={itemId:12,storeId:7,storeName:'Store',title:'Item',revision:'1',gtin:''};
 try{
  const request=fixture([variant]);assert.deepEqual(await api.operatorSharedCatalogue(browser,'Synthetic',8),[variant]);
  assert.equal(new URL(request[0].url).searchParams.get('after'),'8');
  for(const bad of [null,{},Array(51).fill(variant),[null],[{...variant,productId:0}],[{...variant,variantId:0}],
    [{...variant,title:''}],[{...variant,title:1}],[{...variant,brand:null}],[{...variant,label:''}],[{...variant,label:false}],
    [{...variant,revision:'0'}],[{...variant,revision:1}],[{...variant,scopeStoreId:0}],[{...variant,gtin:4}],[{...variant,gtin:'invalid'}],
    [{...variant,attributes:null}],[{...variant,attributes:{nested:{}}}],[{...variant,attributes:[]}],[variant,variant],[privateVariant]]){
   fixture(bad);await assert.rejects(api.operatorSharedCatalogue(browser,'',0),rejected(503));
  }
  fixture([variant]);await assert.rejects(api.operatorSharedCatalogue(browser,'',9),rejected(503));
  fixture([variant,privateVariant]);await assert.rejects(api.storeSharedCatalogue(browser,7),rejected(503));
  fixture([privateVariant]);assert.deepEqual(await api.storeSharedCatalogue(browser,7),[privateVariant]);
  fixture([{...privateVariant,scopeStoreId:8}]);await assert.rejects(api.storeSharedCatalogue(browser,7),rejected(503));
  fixture([proposal]);assert.deepEqual(await api.storeCatalogueProposals(browser,7,13),[proposal]);
  for(const bad of [null,{},Array(51).fill(proposal),[null],[{...proposal,id:0}],[{...proposal,storeId:0}],[{...proposal,storeName:1}],
   [{...proposal,scope:'foreign'}],[{...proposal,scope:['shared']}],[{...proposal,title:''}],[{...proposal,title:1}],[{...proposal,brand:null}],
   [{...proposal,label:''}],[{...proposal,label:1}],[{...proposal,attributes:null}],[{...proposal,attributes:[]}],[{...proposal,attributes:{x:{}}}],
   [{...proposal,gtin:4}],[{...proposal,gtin:'x'}],[{...proposal,state:'bad'}],[{...proposal,state:['pending']}],[{...proposal,note:null}],
   [{...proposal,promotionVariants:[]}],[{...promotion,promotionVariants:[variant]}],[{...promotion,promotionImages:null}],
   [{...promotion,promotionImages:[]}],[{...promotion,promotionImages:[null]}],[{...promotion,promotionImages:[{variantId:8,digest:''}]}],
   [{...promotion,promotionImages:[{variantId:9,digest:2}]}],[{...promotion,promotionImages:[{variantId:9,digest:'nothex'}]}],
   [{...proposal,promotionImages:[]}],[{...proposal,variant}],[{...proposal,state:'approved',variant:privateVariant}],
   [proposal,proposal],[{...proposal,storeId:8}]]){
    fixture(bad);await assert.rejects(api.storeCatalogueProposals(browser,7),rejected(503));
  }
  fixture([proposal]);await assert.rejects(api.storeCatalogueProposals(browser,7,14),rejected(503));
  fixture([{...proposal,state:'approved',scope:'store',variant:privateVariant}]);
  assert.equal((await api.storeCatalogueProposals(browser,7))[0].variant.scopeStoreId,7);
  fixture([{...proposal,state:'approved',variant}]);assert.equal((await api.operatorCatalogueProposals(browser))[0].state,'approved');
  fixture(promotion);assert.deepEqual(await api.requestCataloguePromotion(browser,7,{requestId:rid,variantId:9,consent:true}),promotion);
  fixture(promotion);await assert.rejects(api.requestCataloguePromotion(browser,7,{requestId:rid,variantId:10,consent:true}),rejected(503));
  fixture(proposal);assert.deepEqual(await api.submitCatalogueProposal(browser,7,input),proposal);
  for(const key of ['scope','title','brand','label','gtin','categoryId']){
   const other=key==='scope'?'store':key==='gtin'?'4006381333931':key==='categoryId'?5:'Other';
   fixture({...proposal,[key]:other});await assert.rejects(api.submitCatalogueProposal(browser,7,input),rejected(503));
  }
  fixture([variant]);assert.deepEqual(await api.catalogueProposalCandidates(browser,14,'',8),[variant]);
  fixture([variant]);await assert.rejects(api.catalogueProposalCandidates(browser,14,'',9),rejected(503));
  fixture({...proposal,state:'rejected'});assert.equal((await api.resolveCatalogueProposal(browser,14,{decision:'reject',note:'No match'})).state,'rejected');
  fixture(proposal);await assert.rejects(api.resolveCatalogueProposal(browser,14,{decision:'reject',note:'No match'}),rejected(503));
  fixture([legacy]);assert.deepEqual(await api.operatorLegacyCatalogue(browser,11),[legacy]);
  for(const bad of [null,{},Array(51).fill(legacy),[null],[{...legacy,itemId:0}],[{...legacy,storeId:0}],[{...legacy,storeName:1}],[{...legacy,title:null}],[{...legacy,revision:'0'}],[{...legacy,gtin:1}],[{...legacy,gtin:'x'}],[legacy,legacy]]){
   fixture(bad);await assert.rejects(api.operatorLegacyCatalogue(browser),rejected(503));
  }
  fixture({itemId:12});await api.operatorLinkSharedIdentity(browser,7,12,9,'1');
  fixture({itemId:13});await assert.rejects(api.operatorLinkSharedIdentity(browser,7,12,9,'1'),rejected(503));
  fixture([{reason:'gtin',variant}]);assert.deepEqual(await api.reviewOperatorSharedCatalogue(browser,input),[{reason:'gtin',variant}]);
  for(const bad of [null,[null],[{reason:'other',variant}],[{reason:['gtin'],variant}],[{reason:'gtin',variant:null}]]){
   fixture(bad);await assert.rejects(api.reviewOperatorSharedCatalogue(browser,input),rejected(503));
  }
  const shop={storeId:7,name:'Store'};fixture([shop]);assert.deepEqual(await api.operatorSharedVariantStores(browser,9,6),[shop]);
  for(const bad of [null,Array(51).fill(shop),[null],[{...shop,storeId:0}],[{...shop,name:null}],[shop,shop]]){
   fixture(bad);await assert.rejects(api.operatorSharedVariantStores(browser,9),rejected(503));
  }
  fixture([shop]);await assert.rejects(api.operatorSharedVariantStores(browser,9,7),rejected(503));
  fixture({...variant,categoryId:4});assert.deepEqual(await api.createOperatorSharedProduct(browser,input),{...variant,categoryId:4});
  fixture(variant);await assert.rejects(api.createOperatorSharedProduct(browser,input),rejected(503));
  await assert.rejects(api.createOperatorSharedProduct(browser,{...input,categoryId:0}),rejected(400));
  fixture(variant);assert.deepEqual(await api.addOperatorSharedVariant(browser,4,{...input,revision:'1'}),variant);
  fixture({...variant,productId:5});await assert.rejects(api.addOperatorSharedVariant(browser,4,{...input,revision:'1'}),rejected(503));
  fixture({revision:'2'});assert.equal(await api.updateOperatorSharedProduct(browser,4,{...input,revision:'1'}),'2');
  fixture({revision:'0'});await assert.rejects(api.updateOperatorSharedProduct(browser,4,{...input,revision:'1'}),rejected(503));
  fixture(variant);assert.deepEqual(await api.updateOperatorSharedVariant(browser,9,{...input,revision:'1'}),variant);
  fixture({...variant,variantId:10});await assert.rejects(api.updateOperatorSharedVariant(browser,9,{...input,revision:'1'}),rejected(503));
  fixture(receipt);assert.deepEqual(await api.createStoreSharedCatalogueOffer(browser,7,offer),receipt);
  const measured={...offer,unit:'عبوة 250 غ',priceMinor:300,stockQty:8,
   measurement:{kind:'mass',baseAmount:250,availableBase:2000,rateMinor:1200}};
  fixture(receipt);assert.deepEqual(await api.createStoreSharedCatalogueOffer(browser,7,measured),receipt);
  for(const bad of [
   {...measured,unit:'عبوة 250 مل'}, {...measured,stockQty:7}, {...measured,priceMinor:301},
   {...measured,measurement:null}, {...measured,measurement:{...measured.measurement,kind:'weight'}},
   {...measured,measurement:{...measured.measurement,baseAmount:0}},
   {...measured,measurement:{...measured.measurement,availableBase:-1}},
   {...measured,measurement:{...measured.measurement,rateMinor:Number.MAX_SAFE_INTEGER+1}}
  ]){
   const calls=fixture(receipt);await assert.rejects(api.createStoreSharedCatalogueOffer(browser,7,bad),rejected(400));assert.equal(calls.length,0);
  }
  const measuredJob={requestId:rid,commands:[{title:'Milk',input:measured}],next:0,rejection:null,closed:false};
  fixture(measuredJob);assert.deepEqual(await api.createStoreCatalogueImport(browser,7,{requestId:rid,commands:measuredJob.commands}),measuredJob);
  fixture([measuredJob]);assert.deepEqual(await api.getStoreCatalogueImport(browser,7),measuredJob);
  for(const bad of [
   {title:'Milk',input:measured,update:{itemId:12,title:'Milk',revision:'1'}},
   {title:'Milk',input:{...measured,measurement:{...measured.measurement,extra:true}}},
   {title:'Milk',input:{...measured,stockQty:7}},
   {title:'Milk',input:{...measured,priceMinor:301}}
  ]){
   const calls=fixture(measuredJob);
   await assert.rejects(api.createStoreCatalogueImport(browser,7,{requestId:rid,commands:[bad]}),rejected(400));
   assert.equal(calls.length,0);
   fixture([{...measuredJob,commands:[bad]}]);await assert.rejects(api.getStoreCatalogueImport(browser,7),rejected(503));
  }
  fixture({...measuredJob,commands:[{title:'Milk',input:{...measured,measurement:{...measured.measurement,rateMinor:2400},priceMinor:600}}]});
  await assert.rejects(api.createStoreCatalogueImport(browser,7,{requestId:rid,commands:measuredJob.commands}),rejected(503));
  const importJob={requestId:rid,commands:[{title:'Milk',input:offer}],next:0,rejection:null,closed:false};
  fixture([importJob]);assert.deepEqual(await api.getStoreCatalogueImport(browser,7),importJob);
  fixture([]);assert.equal(await api.getStoreCatalogueImport(browser,7),null);
  fixture(importJob);assert.deepEqual(await api.createStoreCatalogueImport(browser,7,{requestId:rid,commands:importJob.commands}),importJob);
  fixture({...importJob,next:1});assert.equal((await api.stepStoreCatalogueImport(browser,7,rid,0)).next,1);
  fixture({...importJob,closed:true});assert.equal((await api.stepStoreCatalogueImport(browser,7,rid,0,true)).closed,true);
  for(const bad of [null,{}, {...importJob,next:2},{...importJob,rejection:409,next:1},
   {...importJob,commands:[]},{...importJob,commands:[...importJob.commands,...importJob.commands]},
   {...importJob,commands:[{title:'Milk',input:{...offer,variantId:0}}]}]){
   fixture([bad]);await assert.rejects(api.getStoreCatalogueImport(browser,7),rejected(503));
  }
  fixture({...importJob,requestId:'00000000-0000-4000-8000-000000000099'});
  await assert.rejects(api.stepStoreCatalogueImport(browser,7,rid,0),rejected(503));
  fixture({...importJob,commands:[{title:'Changed',input:offer}]});
  await assert.rejects(api.createStoreCatalogueImport(browser,7,{requestId:rid,commands:importJob.commands}),rejected(503));
  const update={itemId:12,title:'Milk · litre',revision:'2'};
  const updating={...importJob,commands:[{title:'Milk',input:offer,update}]};
  fixture(updating);assert.deepEqual(await api.createStoreCatalogueImport(browser,7,{requestId:rid,commands:updating.commands}),updating);
  for(const invalid of [{...update,itemId:0},{...update,revision:'0'},{...update,title:''}]){
   fixture([{...updating,commands:[{title:'Milk',input:offer,update:invalid}]}]);
   await assert.rejects(api.getStoreCatalogueImport(browser,7),rejected(503));
  }
  fixture(updating);await assert.rejects(api.createStoreCatalogueImport(browser,7,{requestId:rid,commands:importJob.commands}),rejected(503));


  for(const [key,value] of [['storeId',8],['requestId','other'],['variantId',10],['itemId',0]]){fixture({...receipt,[key]:value});await assert.rejects(api.createStoreSharedCatalogueOffer(browser,7,offer),rejected(503));}
  for(const [key,value] of [['requestId','bad'],['variantId',0],['unit',0],['unit',''],['unit',' trim'],['unit','x'.repeat(41)],['priceMinor',1.5],['priceMinor',-1],['currency','YER\n'],['stockQty',1.5],['stockQty',-1],['stockQty',2147483648],['available',1]]){
   const calls=fixture(receipt);await assert.rejects(api.createStoreSharedCatalogueOffer(browser,7,{...offer,[key]:value}),rejected(400));assert.equal(calls.length,0);
  }
  for(const call of [
   ()=>api.operatorSharedCatalogue(browser,' x'),()=>api.operatorSharedCatalogue(browser,'x'.repeat(121)),()=>api.operatorSharedCatalogue(browser,'',-1),()=>api.operatorSharedCatalogue(browser,'',1.5),
   ()=>api.storeSharedCatalogue(browser,0),()=>api.catalogueProposalCandidates(browser,0),()=>api.operatorLegacyCatalogue(browser,-1),()=>api.storeCatalogueProposals(browser,0),
   ()=>api.submitCatalogueProposal(browser,0,input),()=>api.submitCatalogueProposal(browser,7,{...input,requestId:'bad'}),
   ()=>api.requestCataloguePromotion(browser,7,{requestId:rid,variantId:9,consent:false}),()=>api.requestCataloguePromotion(browser,0,{requestId:rid,variantId:9,consent:true}),
   ()=>api.requestCataloguePromotion(browser,7,{requestId:rid,variantId:0,consent:true}),()=>api.requestCataloguePromotion(browser,7,{requestId:'bad',variantId:9,consent:true}),
   ()=>api.resolveCatalogueProposal(browser,0,{}),()=>api.operatorLinkSharedIdentity(browser,0,12,9,'1'),()=>api.operatorLinkSharedIdentity(browser,7,0,9,'1'),
   ()=>api.operatorLinkSharedIdentity(browser,7,12,0,'1'),()=>api.operatorLinkSharedIdentity(browser,7,12,9,'0'),
   ()=>api.operatorSharedVariantStores(browser,0),()=>api.operatorSharedVariantStores(browser,9,-1),()=>api.operatorSharedVariantStores(browser,9,1.5),
   ()=>api.addOperatorSharedVariant(browser,0,{revision:'1'}),()=>api.addOperatorSharedVariant(browser,4,{revision:'0'}),
   ()=>api.updateOperatorSharedProduct(browser,0,{revision:'1'}),()=>api.updateOperatorSharedProduct(browser,4,{revision:'0'}),
   ()=>api.updateOperatorSharedVariant(browser,0,{revision:'1'}),()=>api.updateOperatorSharedVariant(browser,9,{revision:'0'}),
   ()=>api.createStoreSharedCatalogueOffer(browser,0,offer)
  ]){const calls=fixture({});await assert.rejects(call(),rejected(400));assert.equal(calls.length,0);}
  for(const call of [
   ()=>api.operatorSharedCatalogue(browser),()=>api.storeSharedCatalogue(browser,7),()=>api.storeCatalogueProposals(browser,7),()=>api.operatorCatalogueProposals(browser),
   ()=>api.catalogueProposalCandidates(browser,14),()=>api.submitCatalogueProposal(browser,7,input),()=>api.requestCataloguePromotion(browser,7,{requestId:rid,variantId:9,consent:true}),
   ()=>api.resolveCatalogueProposal(browser,14,{}),()=>api.operatorLegacyCatalogue(browser),()=>api.operatorLinkSharedIdentity(browser,7,12,9,'1'),
   ()=>api.reviewOperatorSharedCatalogue(browser,input),()=>api.operatorSharedVariantStores(browser,9),()=>api.createOperatorSharedProduct(browser,input),
   ()=>api.addOperatorSharedVariant(browser,4,{revision:'1'}),()=>api.updateOperatorSharedProduct(browser,4,{revision:'1'}),
   ()=>api.updateOperatorSharedVariant(browser,9,{revision:'1'}),()=>api.createStoreSharedCatalogueOffer(browser,7,offer)
  ]){fixture({code:'forbidden'},403);await assert.rejects(call(),rejected(403));}
 }finally{global.fetch=originalFetch}
});

test('vehicle fuel and maintenance enforce immutable receipt, ordered cursor and valid calendar',async()=>{
 const api=client('browser'), requestId='12345678-abcd-4000-8000-123456789abc';
 const input={requestId,captainPersonId:3,vehicleRevision:2,fuelType:'diesel',volumeMl:12550,odometerKm:100,fueledOn:'2026-12-20',reference:'Receipt'};
 const row={...input,id:10,operatorPersonId:7,vehicleType:'car',plateNumber:'ABC-1',makeModel:'Toyota',recordedAt:'2026-12-20T00:00:00Z'};
 const reminder={captainPersonId:3,revision:1,nextDue:'2026-12-20'};
 try{
  fixture([row,{...row,id:9}]);assert.equal((await api.operatorVehicleFuelReports(browser,11)).length,2);
  for(const bad of [null,{},Array(101).fill(row),[null],[row,row],[{...row,id:11}],[{...row,id:12}],[{...row,id:9},row]]){
   fixture(bad);await assert.rejects(api.operatorVehicleFuelReports(browser,11),rejected(503));
  }
  for(const [key,bad] of [['captainPersonId',0],['vehicleRevision',0],['fuelType',1],['fuelType','unknown'],['volumeMl','1'],['volumeMl',1.1],['volumeMl',0],['volumeMl',1000000001],['odometerKm','1'],['odometerKm',0.5],['odometerKm',-1],['odometerKm',10000001],['fueledOn',1],['fueledOn','bad'],['fueledOn','1899-12-31'],['fueledOn','2026-02-30'],['reference',1],['reference',' '],['reference','x'.repeat(121)],['reference','x\u0001'],['id',0],['operatorPersonId',0],['requestId','bad'],['vehicleType',1],['vehicleType','plane'],['plateNumber',1],['plateNumber',''],['plateNumber','x'.repeat(33)],['makeModel',1],['makeModel',''],['makeModel','x'.repeat(81)],['recordedAt',1],['recordedAt','bad']]){
   fixture([{...row,[key]:bad}]);await assert.rejects(api.operatorVehicleFuelReports(browser),rejected(503));
  }
  const calls=fixture(row);assert.deepEqual(await api.recordVehicleFuel(browser,{...input,reference:' Receipt '}),row);
  assert.equal((await calls[0].json()).reference,'Receipt');
  for(const [key,bad] of [['requestId','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'],['captainPersonId',4],['vehicleRevision',3],['fuelType','other'],['volumeMl',1],['odometerKm',0],['fueledOn','2026-12-21'],['reference','Different']]){
   fixture({...row,[key]:bad});await assert.rejects(api.recordVehicleFuel(browser,input),rejected(503));
  }
  for(const invalid of [{...input,requestId:'bad'},{...input,reference:null},{...input,volumeMl:0},{...input,odometerKm:-1},{...input,fueledOn:'2026-02-30'}]){
   const calls=fixture(row);await assert.rejects(api.recordVehicleFuel(browser,invalid),rejected(400));assert.equal(calls.length,0);
  }
  const blocked=fixture([row]);await assert.rejects(api.operatorVehicleFuelReports(browser,0),rejected(400));assert.equal(blocked.length,0);
  fixture({},403);await assert.rejects(api.operatorVehicleFuelReports(browser),rejected(403));
  fixture({},409);await assert.rejects(api.recordVehicleFuel(browser,input),rejected(409));
  fixture(reminder);assert.deepEqual(await api.captainMaintenanceReminder(browser),reminder);
  fixture({...reminder,revision:0,nextDue:null});assert.equal((await api.captainMaintenanceReminder(browser)).nextDue,null);
  for(const bad of [null,{...reminder,captainPersonId:0},{...reminder,revision:'1'},{...reminder,revision:-1},{...reminder,revision:1.5},{...reminder,revision:Number.MAX_SAFE_INTEGER},{...reminder,revision:0},{...reminder,nextDue:1},{...reminder,nextDue:'bad'},{...reminder,nextDue:'1899-12-31'},{...reminder,nextDue:'2091-01-01'},{...reminder,nextDue:'2026-02-30'}]){
   fixture(bad);await assert.rejects(api.captainMaintenanceReminder(browser),rejected(503));
  }
  fixture(reminder);assert.deepEqual(await api.updateCaptainMaintenanceReminder(browser,{revision:0,nextDue:reminder.nextDue}),reminder);
  fixture(reminder);assert.deepEqual(await api.updateCaptainMaintenanceReminder(browser,{revision:1,nextDue:reminder.nextDue}),reminder);
  fixture({...reminder,revision:2,nextDue:null});assert.equal((await api.updateCaptainMaintenanceReminder(browser,{revision:1,nextDue:null})).nextDue,null);
  for(const bad of [{...reminder,revision:3},{...reminder,nextDue:'2026-12-21'}]){
   fixture(bad);await assert.rejects(api.updateCaptainMaintenanceReminder(browser,{revision:1,nextDue:reminder.nextDue}),rejected(503));
  }
  for(const body of [{revision:-1,nextDue:null},{revision:1,nextDue:'2026-02-30'}]){
   const calls=fixture(reminder);await assert.rejects(api.updateCaptainMaintenanceReminder(browser,body),rejected(400));assert.equal(calls.length,0);
  }
  fixture({},403);await assert.rejects(api.captainMaintenanceReminder(browser),rejected(403));
  fixture({},409);await assert.rejects(api.updateCaptainMaintenanceReminder(browser,{revision:1,nextDue:null}),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('inventory procurement and shipments enforce intent, conservation and exclusive owner pages',async()=>{
 const api=client('browser');
 const id='11111111-1111-4111-8111-111111111111', other='22222222-2222-4222-8222-222222222222', stockId='33333333-3333-4333-8333-333333333333', branchId='44444444-4444-4444-8444-444444444444';
 const supplier={id,requestId:other,storeId:7,name:'Supplier',active:true,revision:'1'};
 const order={id,requestId:other,stockId,storeId:7,itemId:8,quantity:5,supplier:'Supplier',unit:'piece',supplierId:id};
 const progress={...order,received:2,cancelled:1};
 const shipment={id:other,stockId,branchId,storeId:7,itemId:8,quantity:5,received:0,returned:0,lost:0,reference:'Dispatch',unit:'piece'};
 const dispatch={action:'dispatch',requestId:other,stockId,branchId,quantity:5,reference:'Dispatch'};
 const event={requestId:other,quantity:5,reference:'Dispatch',action:'dispatch',recordedAt:'2026-12-20T00:00:00Z'};
 const batchInput={requestId:other,supplierId:id,lines:[{itemId:8,quantity:5}]};
 const batch={id,requestId:other,supplierId:id,storeId:7,supplier:'Supplier',lines:[{itemId:8,orderId:other,stockId,quantity:5,received:0,cancelled:0,unit:'piece'}]};
 try{
  fixture([supplier]);assert.deepEqual(await api.suppliers(browser,7),[supplier]);
  for(const bad of [null,Array(101).fill(supplier),[null],[supplier,supplier],[{...supplier,id:'bad'}],[{...supplier,requestId:'bad'}],[{...supplier,storeId:8}],[{...supplier,name:' '}],[{...supplier,active:1}],[{...supplier,revision:'0'}],[{...supplier,extra:true}]]){
   fixture(bad);await assert.rejects(api.suppliers(browser,7),rejected(503));
  }
  fixture([supplier]);await assert.rejects(api.suppliers(browser,7,id),rejected(503));
  fixture(supplier);assert.deepEqual(await api.createSupplier(browser,7,{requestId:other,name:'Supplier'}),supplier);
  for(const bad of [{...supplier,storeId:8},{...supplier,requestId:id},{...supplier,name:'Other'}]){fixture(bad);await assert.rejects(api.createSupplier(browser,7,{requestId:other,name:'Supplier'}),rejected(503));}
  fixture({...supplier,active:false,revision:'2'});assert.equal((await api.setSupplierActive(browser,7,id,'1',false)).active,false);
  for(const bad of [{...supplier,storeId:8,active:false},{...supplier,id:other,active:false},supplier]){fixture(bad);await assert.rejects(api.setSupplierActive(browser,7,id,'1',false),rejected(503));}
  const badSupplier=fixture(supplier);await assert.rejects(api.setSupplierActive(browser,7,id,1,false),rejected(400));assert.equal(badSupplier.length,0);
  fixture([progress]);assert.deepEqual(await api.purchaseOrders(browser,7,8),[progress]);
  for(const bad of [null,Array(101).fill(progress),[null],[progress,progress],[{...progress,id:'bad'}],[{...progress,requestId:'bad'}],[{...progress,stockId:'bad'}],[{...progress,storeId:8}],[{...progress,itemId:9}],[{...progress,supplier:' '}],[{...progress,quantity:0}],[{...progress,supplierId:'bad'}],[{...progress,unit:''}],[{...progress,received:-1}],[{...progress,cancelled:-1}],[{...progress,cancelled:4}]]){
   fixture(bad);await assert.rejects(api.purchaseOrders(browser,7,8),rejected(503));
  }
  fixture([progress]);await assert.rejects(api.purchaseOrders(browser,7,8,id),rejected(503));
  const purchase={requestId:other,quantity:5,supplier:'Supplier',supplierId:id};
  fixture(order);assert.deepEqual(await api.createPurchaseOrder(browser,7,8,purchase),order);
  for(const bad of [{...order,storeId:8},{...order,itemId:9},{...order,requestId:id},{...order,supplier:'Other'},{...order,quantity:6},{...order,supplierId:other}]){
   fixture(bad);await assert.rejects(api.createPurchaseOrder(browser,7,8,purchase),rejected(503));
  }
  fixture(shipment);assert.deepEqual(await api.recordStockShipment(browser,7,8,dispatch),shipment);
  for(const bad of [{...shipment,id:id},{...shipment,stockId:id},{...shipment,branchId:id},{...shipment,quantity:6},{...shipment,reference:'Other'}]){
   fixture(bad);await assert.rejects(api.recordStockShipment(browser,7,8,dispatch),rejected(503));
  }
  const receive={action:'receive',requestId:id,shipmentId:other,quantity:2,reference:'Arrival'};
  fixture({...shipment,received:2});assert.equal((await api.recordStockShipment(browser,7,8,receive)).received,2);
  fixture({...shipment,id:id,received:2});await assert.rejects(api.recordStockShipment(browser,7,8,receive),rejected(503));
  fixture([shipment]);assert.deepEqual(await api.stockShipments(browser,7,8),[shipment]);
  for(const bad of [null,Array(101).fill(shipment),[null],[shipment,shipment],[{...shipment,id:'bad'}],[{...shipment,stockId:'bad'}],[{...shipment,branchId:'bad'}],[{...shipment,storeId:8}],[{...shipment,itemId:9}],[{...shipment,quantity:0}],[{...shipment,received:-1}],[{...shipment,returned:-1}],[{...shipment,lost:-1}],[{...shipment,lost:6}],[{...shipment,reference:''}],[{...shipment,unit:''}]]){
   fixture(bad);await assert.rejects(api.stockShipments(browser,7,8),rejected(503));
  }
  fixture([shipment]);await assert.rejects(api.stockShipments(browser,7,8,other),rejected(503));
  fixture([event]);assert.deepEqual(await api.stockShipmentEvents(browser,7,8,other),[event]);
  for(const bad of [null,Array(101).fill(event),[null],[event,event],[{...event,requestId:'bad'}],[{...event,quantity:0}],[{...event,reference:' '}],[{...event,action:'other'}],[{...event,action:['dispatch']}],[{...event,recordedAt:false}],[{...event,recordedAt:'bad'}]]){
   fixture(bad);await assert.rejects(api.stockShipmentEvents(browser,7,8,other),rejected(503));
  }
  fixture([event]);await assert.rejects(api.stockShipmentEvents(browser,7,8,other,other),rejected(503));
  fixture(batch);assert.deepEqual(await api.createPurchaseBatch(browser,7,batchInput),batch);
  fixture([batch]);assert.deepEqual(await api.purchaseBatches(browser,7),[batch]);
  for(const bad of [null,Array(51).fill(batch),[null],[batch,batch],[{...batch,id:'bad'}],[{...batch,requestId:'bad'}],[{...batch,supplierId:'bad'}],[{...batch,storeId:8}],[{...batch,supplier:null}],[{...batch,supplier:''}],[{...batch,supplier:'x'.repeat(121)}],[{...batch,supplier:'x\u0001'}],[{...batch,lines:null}],[{...batch,lines:[]}],[{...batch,lines:Array(51).fill(batch.lines[0])}],
   ...['itemId','orderId','stockId','quantity','received','cancelled','unit'].flatMap(key=>[null,-1].map(bad=>[{...batch,lines:[{...batch.lines[0],[key]:bad}]}])),
   [{...batch,lines:[{...batch.lines[0],received:6}]}],[{...batch,lines:[batch.lines[0],batch.lines[0]]}]]){
   fixture(bad);await assert.rejects(api.purchaseBatches(browser,7),rejected(503));
  }
  fixture([batch]);await assert.rejects(api.purchaseBatches(browser,7,id),rejected(503));
  for(const bad of [{...batch,requestId:id},{...batch,supplierId:other},{...batch,lines:[{...batch.lines[0],received:1}]},{...batch,lines:[{...batch.lines[0],cancelled:1}]},{...batch,lines:[{...batch.lines[0],quantity:6}]},{...batch,lines:[{...batch.lines[0],itemId:9}]}]){
   fixture(bad);await assert.rejects(api.createPurchaseBatch(browser,7,batchInput),rejected(503));
  }
  for(const call of [
   ()=>api.suppliers(browser,0),()=>api.suppliers(browser,7,'bad'),()=>api.createSupplier(browser,0,{requestId:other,name:'Supplier'}),()=>api.createSupplier(browser,7,{requestId:'bad',name:'Supplier'}),()=>api.createSupplier(browser,7,{requestId:other,name:' '}),
   ()=>api.setSupplierActive(browser,0,id,'1',true),()=>api.setSupplierActive(browser,7,'bad','1',true),()=>api.setSupplierActive(browser,7,id,'1',1),()=>api.setSupplierActive(browser,7,id,'9223372036854775808',true),
   ()=>api.purchaseOrders(browser,0,8),()=>api.purchaseOrders(browser,7,0),()=>api.purchaseOrders(browser,7,8,'bad'),()=>api.createPurchaseOrder(browser,7,8,{...purchase,quantity:0}),
   ()=>api.stockShipments(browser,0,8),()=>api.stockShipments(browser,7,0),()=>api.stockShipments(browser,7,8,'bad'),()=>api.stockShipmentEvents(browser,7,8,'bad'),()=>api.stockShipmentEvents(browser,7,8,other,'bad'),
   ()=>api.recordStockShipment(browser,7,8,{...dispatch,requestId:'bad'}),()=>api.recordStockShipment(browser,7,8,{...dispatch,stockId:'bad'}),()=>api.recordStockShipment(browser,7,8,{...dispatch,branchId:'bad'}),()=>api.recordStockShipment(browser,7,8,{...dispatch,quantity:0}),()=>api.recordStockShipment(browser,7,8,{...dispatch,reference:' '}),
   ()=>api.recordStockShipment(browser,7,8,{...receive,action:['receive']}),()=>api.recordStockShipment(browser,7,8,{...receive,shipmentId:'bad'}),
   ()=>api.purchaseBatches(browser,0),()=>api.purchaseBatches(browser,7,'bad'),()=>api.createPurchaseBatch(browser,7,{...batchInput,requestId:'bad'}),()=>api.createPurchaseBatch(browser,7,{...batchInput,supplierId:'bad'}),()=>api.createPurchaseBatch(browser,7,{...batchInput,lines:[]}),()=>api.createPurchaseBatch(browser,7,{...batchInput,lines:[{itemId:8,quantity:0}]}),()=>api.createPurchaseBatch(browser,7,{...batchInput,lines:[batchInput.lines[0],batchInput.lines[0]]})
  ]){const calls=fixture({});await assert.rejects(call(),rejected(400));assert.equal(calls.length,0);}
  for(const call of [
   ()=>api.suppliers(browser,7),()=>api.createSupplier(browser,7,{requestId:other,name:'Supplier'}),()=>api.setSupplierActive(browser,7,id,'1',true),
   ()=>api.purchaseOrders(browser,7,8),()=>api.createPurchaseOrder(browser,7,8,purchase),()=>api.stockShipments(browser,7,8),
   ()=>api.stockShipmentEvents(browser,7,8,other),()=>api.recordStockShipment(browser,7,8,dispatch),()=>api.purchaseBatches(browser,7),()=>api.createPurchaseBatch(browser,7,batchInput)
  ]){fixture({},403);await assert.rejects(call(),rejected(403));}
 }finally{global.fetch=originalFetch}
});

test('lot receipt and balance contracts reject corrupted expiry, scope, quantity and replay identity',async()=>{
 const api=client('browser'), requestId='11111111-1111-4111-8111-111111111111', orderId='22222222-2222-4222-8222-222222222222', stockId='33333333-3333-4333-8333-333333333333', branchId='44444444-4444-4444-8444-444444444444';
 const input={requestId,stockId,quantity:2,reference:'receipt',lotCode:'LOT-1',expiresOn:'2027-01-01',branchId};
 const lot={...input,orderId,itemId:8,recordedAt:'2026-12-20T00:00:00Z'};
 const receipt={requestId,stockId,quantity:2,reference:'receipt',branchId,locationStockId:orderId,storeId:7,itemId:8,unit:'piece',availableBefore:1,availableAfter:3};
 const balance={id:requestId,lotId:orderId,stockId,branchId,code:'LOT-1',expiresOn:'2027-01-01',unit:'piece',quantity:2};
 const adjustment={requestId,stockId,lotId:orderId,expectedQuantity:2,quantity:1,reason:'damaged'};
 const adjusted={requestId,stockId,lotId:orderId,storeId:7,itemId:8,quantity:1,remaining:1,reason:'damaged'};
 try{
  fixture({lot,receipt});assert.deepEqual(await api.receivePurchaseLot(browser,7,8,orderId,input),receipt);
  fixture([lot]);assert.deepEqual(await api.purchaseLots(browser,7,8),[lot]);
  fixture([{...lot,branchId:null,expiresOn:null}]);assert.equal((await api.purchaseLots(browser,7,8))[0].expiresOn,null);
  for(const bad of [null,Array(101).fill(lot),[null],[lot,lot],[{...lot,requestId:'bad'}],[{...lot,orderId:'bad'}],[{...lot,stockId:'bad'}],
   [{...lot,itemId:0}],[{...lot,itemId:9}],[{...lot,lotCode:null}],[{...lot,lotCode:''}],[{...lot,lotCode:' LOT'}],[{...lot,lotCode:'x'.repeat(81)}],[{...lot,lotCode:'x\u0001'}],
   [{...lot,expiresOn:1}],[{...lot,expiresOn:'invalid'}],[{...lot,expiresOn:'1899-01-01'}],[{...lot,expiresOn:'2091-01-01'}],[{...lot,expiresOn:'2026-02-30'}],
   [{...lot,branchId:'bad'}],[{...lot,quantity:0}],[{...lot,reference:null}],[{...lot,reference:''}],[{...lot,reference:'x\u0001'}],[{...lot,reference:'x'.repeat(121)}],
   [{...lot,recordedAt:1}],[{...lot,recordedAt:'invalid'}]]){
   fixture(bad);await assert.rejects(api.purchaseLots(browser,7,8),rejected(503));
  }
  fixture([lot]);await assert.rejects(api.purchaseLots(browser,7,8,requestId),rejected(503));
  for(const [key,value] of [['requestId',orderId],['orderId',requestId],['stockId',orderId],['lotCode','OTHER'],['expiresOn',null],['branchId',null],['quantity',3],['reference','other']]){
   fixture({lot:{...lot,[key]:value},receipt});await assert.rejects(api.receivePurchaseLot(browser,7,8,orderId,input),rejected(503));
  }
  for(const [key,value] of [['storeId',8],['itemId',9],['requestId',orderId],['stockId',orderId],['reference','other'],['branchId',orderId]]){
   fixture({lot,receipt:{...receipt,[key]:value}});await assert.rejects(api.receivePurchaseLot(browser,7,8,orderId,input),rejected(503));
  }
  fixture({lot,receipt:{...receipt,quantity:3,availableAfter:4}});await assert.rejects(api.receivePurchaseLot(browser,7,8,orderId,input),rejected(503));
  fixture(null);await assert.rejects(api.receivePurchaseLot(browser,7,8,orderId,input),rejected(503));
  fixture([balance]);assert.deepEqual(await api.stockLotBalances(browser,7,8),[balance]);
  for(const bad of [null,Array(101).fill(balance),[null],[balance,balance],[{...balance,id:'bad'}],[{...balance,lotId:'bad'}],[{...balance,stockId:'bad'}],
   [{...balance,branchId:'bad'}],[{...balance,code:null}],[{...balance,code:''}],[{...balance,code:' X'}],[{...balance,code:'x'.repeat(81)}],[{...balance,code:'x\u0001'}],
   [{...balance,expiresOn:1}],[{...balance,expiresOn:'bad'}],[{...balance,expiresOn:'1899-01-01'}],[{...balance,expiresOn:'2091-01-01'}],[{...balance,expiresOn:'2026-02-30'}],
   [{...balance,unit:null}],[{...balance,unit:''}],[{...balance,unit:'x\u0001'}],[{...balance,quantity:0}],[{...balance,quantity:2147483648}]]){
    fixture(bad);await assert.rejects(api.stockLotBalances(browser,7,8),rejected(503));
  }
  fixture([balance]);await assert.rejects(api.stockLotBalances(browser,7,8,requestId),rejected(503));
  fixture(adjusted);assert.deepEqual(await api.adjustStockLot(browser,7,8,adjustment),adjusted);
  for(const [key,value] of [['requestId',orderId],['stockId',orderId],['lotId',stockId],['storeId',8],['itemId',9],['quantity',2],['remaining',0],['reason','expired']]){
   fixture({...adjusted,[key]:value});await assert.rejects(api.adjustStockLot(browser,7,8,adjustment),rejected(503));
  }
  fixture(null);await assert.rejects(api.adjustStockLot(browser,7,8,adjustment),rejected(503));
  for(const call of [
   ()=>api.purchaseLots(browser,0,8),()=>api.purchaseLots(browser,7,0),()=>api.purchaseLots(browser,7,8,'bad'),()=>api.receivePurchaseLot(browser,0,8,orderId,input),()=>api.receivePurchaseLot(browser,7,0,orderId,input),()=>api.receivePurchaseLot(browser,7,8,'bad',input),
   ()=>api.receivePurchaseLot(browser,7,8,orderId,{...input,lotCode:' '}),()=>api.receivePurchaseLot(browser,7,8,orderId,{...input,expiresOn:'2026-02-30'}),()=>api.receivePurchaseLot(browser,7,8,orderId,{...input,quantity:0}),
   ()=>api.stockLotBalances(browser,0,8),()=>api.stockLotBalances(browser,7,0),()=>api.stockLotBalances(browser,7,8,'bad'),()=>api.adjustStockLot(browser,7,8,{...adjustment,expectedQuantity:0}),()=>api.adjustStockLot(browser,7,8,{...adjustment,reason:'other'})
  ]){const calls=fixture({});await assert.rejects(call(),rejected(400));assert.equal(calls.length,0);}
  for(const call of [()=>api.purchaseLots(browser,7,8),()=>api.receivePurchaseLot(browser,7,8,orderId,input),()=>api.stockLotBalances(browser,7,8),()=>api.adjustStockLot(browser,7,8,adjustment)]){
   fixture({},403);await assert.rejects(call(),rejected(403));
  }
 }finally{global.fetch=originalFetch}
});

test('order stock review validates the requested order and preserves read failures',async()=>{
 const api=client('browser');
 const lot={lotId:'11111111-1111-4111-8111-111111111111',code:'LOT-A',unit:'piece',expiresOn:'2020-01-01',quantity:2};
 try {
  for(const lots of [[lot],[]]){
   const page={orderId:8,lots,next:null};fixture(page);
   assert.deepEqual(await api.storeOrderStockReview(browser,7,8),page);
  }
  for(const bad of [null,{}, {orderId:9,lots:[lot],next:null},{orderId:8,lots:null,next:null},
   {orderId:8,lots:[{...lot,quantity:0}],next:null},{orderId:8,lots:[{...lot,expiresOn:'bad'}],next:null},
   {orderId:8,lots:[lot,lot],next:null},{orderId:8,lots:[lot],next:lot.lotId},
   {orderId:8,lots:[],next:null,extra:true}]){
   fixture(bad);await assert.rejects(api.storeOrderStockReview(browser,7,8),rejected(503));
  }
  const lots=Array.from({length:100},(_,i)=>({...lot,lotId:`00000000-0000-4000-8000-${String(i+1).padStart(12,'0')}`}));
  const page={orderId:8,lots,next:lots[99].lotId};fixture(page);
  assert.deepEqual(await api.storeOrderStockReview(browser,7,8),page);
  fixture(page);await assert.rejects(api.storeOrderStockReview(browser,7,8,lots[99].lotId),rejected(503));
  fixture({},404);await assert.rejects(api.storeOrderStockReview(browser,7,8),rejected(404));
  const calls=fixture({});await assert.rejects(api.storeOrderStockReview(browser,0,8),rejected(400));assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch}
});

test('Order monitor rejects malformed fields and enforces every selected filter boundary',async()=>{
 const api=client('browser');
 const row={id:42,storeId:7,storeName:'متجر',status:'ready',currency:'YER',totalMinor:500,revision:'3',
  createdAt:'2026-12-20T10:00:00Z',handoverMethod:'delivery',deliverySource:'bthwani',deliveryStage:'assigned',captainId:9,paymentStatus:'held'};
 try{
  for(const bad of [null,[],{items:null,more:false},{items:[],more:1},{items:[],more:false,private:true},
   {items:Array(21).fill(row),more:false},{items:[null],more:false},
   ...[['id',0],['storeId',0],['storeName',null],['storeName',''],['status',1],['status','other'],['currency',1],['currency','X'],
     ['totalMinor','5'],['totalMinor',0.5],['totalMinor',Number.MAX_SAFE_INTEGER+1],['revision',1],['revision','0'],['createdAt',1],['createdAt','bad'],
     ['handoverMethod','other'],['deliverySource','other'],['deliveryStage',1],['paymentStatus',1],['paymentStatus','other'],['captainId',0]]
     .map(([key,value])=>({items:[{...row,[key]:value}],more:false}))]){
   fixture(bad);await assert.rejects(api.operatorOrderMonitor(browser),rejected(503));
  }
  const minimal={id:42,storeId:7,storeName:'متجر',status:'ready',currency:'YER',totalMinor:0,revision:'3',createdAt:row.createdAt};
  fixture({items:[minimal],more:false});assert.deepEqual((await api.operatorOrderMonitor(browser)).items,[minimal]);
  fixture({items:[{...row,deliveryStage:undefined}],more:false});assert.equal((await api.operatorOrderMonitor(browser,{stage:'unassigned'})).items.length,1);
  fixture({items:[{...row,deliverySource:'store',handoverMethod:'pickup'}],more:false});assert.equal((await api.operatorOrderMonitor(browser)).items.length,1);
  for(const filters of [{before:42},{orderId:43},{storeId:8},{status:'accepted'},{stage:'offered'}]){
   fixture({items:[row],more:false});await assert.rejects(api.operatorOrderMonitor(browser,filters),rejected(503));
  }
  fixture({items:[{...row,handoverMethod:'pickup'}],more:false});
  await assert.rejects(api.operatorOrderMonitor(browser,{stage:'all'}),rejected(503));
  fixture({items:[{...row,id:41},row],more:false});await assert.rejects(api.operatorOrderMonitor(browser),rejected(503));
  const page={items:Array.from({length:20},(_,i)=>({...row,id:42-i})),more:true};
  fixture(page);assert.deepEqual(await api.operatorOrderMonitor(browser,{before:43,storeId:7,status:'ready',stage:'assigned'}),page);
  for(const filters of [{before:0},{orderId:-1},{storeId:1.5},{status:'other'},{stage:'other'}]){
   const calls=fixture({});await assert.rejects(api.operatorOrderMonitor(browser,filters),rejected(400));assert.equal(calls.length,0);
  }
 }finally{global.fetch=originalFetch}
});

test('dispatch selection validates candidates, receipts and request scope',async()=>{
 try{
  const api=client('native');
  const candidate={captainPersonId:4,vehicleType:'car',availableUntil:'2027-01-01T12:00:00Z'};
  let requests=fixture([candidate]);
  assert.deepEqual(await api.listStoreBthwaniCandidates(native,7),[candidate]);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/bthwani-candidates');
  assert.equal(requests[0].headers.get('X-Session-Token'),native.token);
  for(const value of [null,{},[null],[{...candidate,captainPersonId:0}],
   [{...candidate,availableUntil:'invalid'}],[{...candidate,vehicleType:'unknown'}],
   [{...candidate,vehicleType:42}],[candidate,candidate]]){
   fixture(value);await assert.rejects(api.listStoreBthwaniCandidates(native,7),rejected(503));
  }
  fixture([{...candidate,vehicleType:null}]);
  assert.equal((await api.listStoreBthwaniCandidates(native,7))[0].vehicleType,null);
  requests=fixture({revision:6});
  await assert.rejects(api.listStoreBthwaniCandidates(native,0),rejected(400));
  await assert.rejects(api.offerOrderToBthwaniCaptain(native,7,8,{revision:0,captainPersonId:4}),rejected(400));
  await assert.rejects(api.offerOrderToBthwaniCaptain(native,7,8,{revision:5,captainPersonId:0}),rejected(400));
  await assert.rejects(api.reofferOrderAutomatic(native,7,0,{revision:5}),rejected(400));
  assert.equal(requests.length,0);
  assert.deepEqual(await api.offerOrderToBthwaniCaptain(native,7,8,{revision:5,captainPersonId:4}),{revision:6});
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/orders/8/offer-captain');
  assert.deepEqual(await requests[0].json(),{revision:5,captainPersonId:4});
  assert.deepEqual(await api.reofferOrderAutomatic(native,7,8,{revision:5}),{revision:6});
  assert.equal(new URL(requests[1].url).pathname,'/stores/7/orders/8/reoffer-automatic');
  fixture({revision:'6'});
  await assert.rejects(api.reofferOrderAutomatic(native,7,8,{revision:5}),rejected(503));
  fixture({},409);
  await assert.rejects(api.offerOrderToBthwaniCaptain(native,7,8,{revision:5,captainPersonId:4}),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('vehicle safety holds validate evidence and preserve authorization and retry responses',async()=>{
 try{
  const api=client('native');
  const uuid='00000000-0000-4000-8000-000000000001';
  const hold={id:1,captainPersonId:4,active:true,placeRequestId:uuid,placedByOperatorId:2,
   placedVehicleRevision:1,vehicleType:'car',plateNumber:'TEST-1',makeModel:'Toyota',
   reason:'Brake issue',returnConditions:'Repair',placedAt:'2027-01-01T12:00:00Z'};
  const released={...hold,active:false,releaseRequestId:uuid,releasedByOperatorId:2,
   releasedVehicleRevision:1,releaseNote:'Repaired',releasedAt:'2027-01-02T12:00:00Z'};
  let requests=fixture([hold,released]);
  // A hold identifier is unique in a history response.
  await assert.rejects(api.captainVehicleSafetyHolds(native),rejected(503));
  fixture([hold]);assert.deepEqual(await api.captainVehicleSafetyHolds(native),[hold]);
  fixture([released]);assert.deepEqual(await api.operatorVehicleSafetyHolds(native,4),[released]);
  for(const change of [
   {id:0},{captainPersonId:0},{active:'true'},{placeRequestId:'invalid'},
   {placedByOperatorId:0},{placedVehicleRevision:0},{vehicleType:'unknown'},
   {plateNumber:''},{plateNumber:'x'.repeat(33)},{makeModel:''},{makeModel:'x'.repeat(81)},
   {reason:' '},{returnConditions:''},{placedAt:'invalid'}
  ]){
   fixture([{...hold,...change}]);await assert.rejects(api.captainVehicleSafetyHolds(native),rejected(503));
  }
  for(const change of [{releaseRequestId:'invalid'},{releasedByOperatorId:0},
   {releasedVehicleRevision:0},{releaseNote:''},{releasedAt:'invalid'}]){
   fixture([{...released,...change}]);await assert.rejects(api.operatorVehicleSafetyHolds(native),rejected(503));
  }
  fixture(Array.from({length:101},(_,i)=>({...hold,id:i+1})));
  await assert.rejects(api.captainVehicleSafetyHolds(native),rejected(503));
  requests=fixture(hold);
  await assert.rejects(api.operatorVehicleSafetyHolds(native,0),rejected(400));
  const place={requestId:uuid,vehicleRevision:1,reason:' Brake issue ',returnConditions:' Repair '};
  await assert.rejects(api.placeOperatorVehicleSafetyHold(native,0,place),rejected(400));
  await assert.rejects(api.placeOperatorVehicleSafetyHold(native,4,{...place,requestId:'invalid'}),rejected(400));
  await assert.rejects(api.placeOperatorVehicleSafetyHold(native,4,{...place,reason:' '}),rejected(400));
  await assert.rejects(api.releaseOperatorVehicleSafetyHold(native,1,{requestId:uuid,vehicleRevision:0,releaseNote:'Repaired'}),rejected(400));
  assert.equal(requests.length,0);
  assert.deepEqual(await api.placeOperatorVehicleSafetyHold(native,4,place),hold);
  assert.deepEqual(await requests[0].json(),{...place,reason:'Brake issue',returnConditions:'Repair'});
  assert.equal(new URL(requests[0].url).pathname,'/operator/fleet/vehicles/4/safety-holds');
  fixture(released);
  assert.deepEqual(await api.releaseOperatorVehicleSafetyHold(native,1,{requestId:uuid,vehicleRevision:1,releaseNote:' Repaired '}),released);
  fixture({},409);
  await assert.rejects(api.captainVehicleSafetyHolds(native),rejected(409));
  await assert.rejects(api.releaseOperatorVehicleSafetyHold(native,1,{requestId:uuid,vehicleRevision:1,releaseNote:'Repaired'}),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('bundle availability validates selection and rejects malformed responses',async()=>{
 const api=client('browser'), components=[{itemId:8,quantity:2},{itemId:9,quantity:3}];
 try{
  let requests=fixture({maxBundles:4});
  assert.equal(await api.previewBundleAvailability(browser,7,components),4);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/bundle-availability/preview');
  assert.deepEqual(await requests[0].json(),{components});
  for(const selection of [[],[components[0],components[0]],[{itemId:0,quantity:1}],[{itemId:8,quantity:0}],
   [{itemId:8,quantity:10001}],[{itemId:8,quantity:1.5}],Array.from({length:51},(_,i)=>({itemId:i+1,quantity:1}))]){
   requests=fixture({});await assert.rejects(api.previewBundleAvailability(browser,7,selection),rejected(400));assert.equal(requests.length,0);
  }
  for(const bad of [null,{}, {maxBundles:-1},{maxBundles:1.5},{maxBundles:2147483648},{maxBundles:1,extra:1}]){
   fixture(bad);await assert.rejects(api.previewBundleAvailability(browser,7,components),rejected(503));
  }
  fixture({},409);await assert.rejects(api.previewBundleAvailability(browser,7,components),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('bundle recipes validate scope, immutable replay and page order',async()=>{
 const api=client('browser'),requestId='11111111-1111-4111-8111-111111111111',id='22222222-2222-4222-8222-222222222222';
 const input={requestId,name:'حزمة',components:[{itemId:8,quantity:2},{itemId:9,quantity:3}]};
 const saved={...input,id,storeId:7};
 try{
  let requests=fixture(saved);
  assert.deepEqual(await api.saveBundleRecipe(browser,7,input),saved);
  assert.deepEqual(await requests[0].json(),input);
  for(const bad of [{...input,requestId:'bad'},{...input,name:' '},{...input,components:[]},
   {...input,components:[input.components[0],input.components[0]]},{...input,components:[{itemId:8,quantity:10001}]}]){
   requests=fixture({});await assert.rejects(api.saveBundleRecipe(browser,7,bad),rejected(400));assert.equal(requests.length,0);
  }
  for(const bad of [{...saved,storeId:8},{...saved,requestId:id},{...saved,name:'other'},
   {...saved,components:[...saved.components].reverse()},{...saved,components:[{itemId:8,quantity:9}]}]){
   fixture(bad);await assert.rejects(api.saveBundleRecipe(browser,7,input),rejected(503));
  }
  fixture([saved]);assert.deepEqual(await api.bundleRecipes(browser,7),[saved]);
  fixture([saved,saved]);await assert.rejects(api.bundleRecipes(browser,7),rejected(503));
  fixture([saved]);await assert.rejects(api.bundleRecipes(browser,7,id),rejected(503));
  fixture({},404);await assert.rejects(api.bundleRecipes(browser,7),rejected(404));
 }finally{global.fetch=originalFetch}
});

test('bundle publication validates receipts and public component projections',async()=>{
 const api=client('browser'),id='22222222-2222-4222-8222-222222222222',requestId='11111111-1111-4111-8111-111111111111';
 const command={requestId,expectedRevision:0,published:true};
 const status={recipeId:id,published:false,revision:0};
 const receipt={recipeId:id,requestId,published:true,revision:1};
 const offer={id:8,storeId:7,title:'Milk',unit:'piece',priceMinor:100,currency:'YER',stockQty:8};
 const bundle={id,name:'Bundle',maxBundles:2,components:[{quantity:3,offer}]};
 try{
  fixture(status);assert.deepEqual(await api.bundlePublication(browser,7,id),status);
  fixture(receipt);assert.deepEqual(await api.setBundlePublication(browser,7,id,command),receipt);
  fixture({...receipt,revision:2});await assert.rejects(api.setBundlePublication(browser,7,id,command),rejected(503));
  const calls=fixture({});await assert.rejects(api.setBundlePublication(browser,7,id,{...command,expectedRevision:-1}),rejected(400));assert.equal(calls.length,0);
  fixture([bundle]);assert.deepEqual(await api.publicBundleRecipes(7),[bundle]);
  for(const bad of [{...bundle,maxBundles:3},{...bundle,components:[{quantity:0,offer}]},
   {...bundle,components:[{quantity:1,offer:{...offer,storeId:8}}]},
   {...bundle,components:[{quantity:1,offer},{quantity:1,offer}]}]){
   fixture([bad]);await assert.rejects(api.publicBundleRecipes(7),rejected(503));
  }
  fixture([bundle,bundle]);await assert.rejects(api.publicBundleRecipes(7),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('bundle assembly validates durable physical receipts and rejects changed commands',async()=>{
 const api=client('browser'),requestId='11111111-1111-4111-8111-111111111111',recipeId='22222222-2222-4222-8222-222222222222';
 const input={requestId,recipeId,outputItemId:9,bundles:2};
 const movements=[
  {stockId:'33333333-3333-4333-8333-333333333333',kind:'assembly_out',quantity:4,availableBefore:10,availableAfter:6},
  {stockId:'44444444-4444-4444-8444-444444444444',kind:'assembly_in',quantity:2,availableBefore:0,availableAfter:2}
 ];
 const receipt={...input,storeId:7,movements};
 try{
  let calls=fixture(receipt);
  assert.deepEqual(await api.assembleStoreBundle(browser,7,input),receipt);
  assert.deepEqual(await calls[0].json(),input);
  fixture(receipt);assert.deepEqual(await api.bundleAssembly(browser,7,requestId),receipt);
  const outputLot={lotId:'55555555-5555-4555-8555-555555555555',code:'OUT',expiresOn:'2026-12-25'};
  const inputLot={lotId:'66666666-6666-4666-8666-666666666666',stockId:movements[0].stockId,code:'A',expiresOn:'2026-12-25',quantity:4};
  const tracked={...receipt,lotTrace:{output:outputLot,inputs:[inputLot]}};
  fixture(tracked);assert.deepEqual(await api.assembleStoreBundle(browser,7,{...input,outputLotCode:'OUT'}),tracked);
  fixture(tracked);await assert.rejects(api.assembleStoreBundle(browser,7,input),rejected(503));
  for(const trace of [{output:{...outputLot,expiresOn:'2026-12-26'},inputs:[inputLot]},
   {output:outputLot,inputs:[{...inputLot,quantity:3}]},{output:outputLot,inputs:[inputLot,inputLot]},
   {output:outputLot,inputs:[{...inputLot,stockId:movements[1].stockId}]}]){
   fixture({...receipt,lotTrace:trace});await assert.rejects(api.bundleAssembly(browser,7,requestId),rejected(503));
  }
  for(const bad of [{...input,bundles:0},{...input,bundles:10001},{...input,outputItemId:0},{...input,recipeId:'bad'}]){
   calls=fixture({});await assert.rejects(api.assembleStoreBundle(browser,7,bad),rejected(400));assert.equal(calls.length,0);
  }
  for(const bad of [{...receipt,storeId:8},{...receipt,bundles:3},{...receipt,outputItemId:10},
   {...receipt,movements:[movements[0],movements[0]]},
   {...receipt,movements:[{...movements[0],availableAfter:5},movements[1]]},
   {...receipt,movements:[movements[0],{...movements[1],quantity:1,availableAfter:1}]}]){
   fixture(bad);await assert.rejects(api.assembleStoreBundle(browser,7,input),rejected(503));
  }
  fixture({},409);await assert.rejects(api.assembleStoreBundle(browser,7,input),rejected(409));
 }finally{global.fetch=originalFetch}
});

test('shipment expiry review validates scope, ordering and pagination',async()=>{
 const api=client('browser'),shipmentId='11111111-1111-4111-8111-111111111111';
 const lot={lotId:'22222222-2222-4222-8222-222222222222',code:'A',unit:'piece',expiresOn:'2026-01-01',quantity:2};
 const page={shipmentId,lots:[lot],next:null};
 try{
  fixture(page);assert.deepEqual(await api.stockShipmentExpiryReview(browser,7,8,shipmentId),page);
  for(const bad of [{...page,shipmentId:lot.lotId},{...page,lots:[lot,lot]},
   {...page,lots:[{...lot,expiresOn:'2026-02-31'}]},{...page,next:lot.lotId}]){
   fixture(bad);await assert.rejects(api.stockShipmentExpiryReview(browser,7,8,shipmentId),rejected(503));
  }
  fixture({},404);await assert.rejects(api.stockShipmentExpiryReview(browser,7,8,shipmentId),rejected(404));
  const calls=fixture({});await assert.rejects(api.stockShipmentExpiryReview(browser,7,8,'bad'),rejected(400));assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch}
});

test('support order scope restricts order ID filter to Operators and checks returned cases',()=>{
 const {validSupportOrderFilter,supportOrderMatches}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/operations/support.js'));
 assert.equal(validSupportOrderFilter(false,undefined),true);
 assert.equal(validSupportOrderFilter(true,8),true);
 assert.equal(validSupportOrderFilter(false,8),false);
 for(const id of [0,-1,1.5,NaN,Number.MAX_SAFE_INTEGER+1])assert.equal(validSupportOrderFilter(true,id),false);
 assert.equal(supportOrderMatches([{orderId:8},{orderId:8}],8),true);
 assert.equal(supportOrderMatches([{orderId:8},{orderId:9}],8),false);
 assert.equal(supportOrderMatches([],8),true);
 assert.equal(supportOrderMatches([{orderId:9}],undefined),true);
});

test('service history validates page order, ownership queries and active separation',async()=>{
 const {parseServiceHistory}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/validation/service-history.js'));
 const parse=x=>x;
 const active={id:4,status:'requested'},items=[{id:3,status:'completed'},{id:2,status:'cancelled'}];
 const page={active:[active],items,more:false};
 try{
  assert.deepEqual(parseServiceHistory(page,parse,['completed','cancelled'],{}),page);
  for(const bad of [{...page,items:[...items].reverse()},{...page,active:[items[0]]},
   {...page,items:[items[0],items[0]]},{...page,more:true}]){
   assert.throws(()=>parseServiceHistory(bad,parse,['completed','cancelled'],{}),rejected(503));
  }
  assert.throws(()=>parseServiceHistory(page,parse,['completed','cancelled'],{before:3}),rejected(503));
  const requests=fixture({});
  for(const query of [{before:0},{id:1,before:2},{id:1.5}]){
   await assert.rejects(client('browser').customerRideHistory(browser,query),rejected(400));
   await assert.rejects(client('browser').customerParcelHistory(browser,query),rejected(400));
  }
  assert.equal(requests.length,0);
  fixture({},403);
  await assert.rejects(client('browser').customerRideHistory(browser),rejected(403));
 }finally{global.fetch=originalFetch}
});

test('Parcel handoff codes are limited to assigned transit and confirmation binds the receipt', async () => {
 const api=client('browser'), stamp='2026-12-19T00:00:00Z';
 const parcel={parcelPolicyVersion:null,parcelPolicyReturnReasons:null,id:7,customerPersonId:3,captainPersonId:9,pickupAreaId:1,pickupAddress:'A',
  dropoffAreaId:2,dropoffAddress:'B',recipientName:'Synthetic',parcelDescription:'Fixture',
  operatorNote:'',status:'in_transit',revision:5,createdAt:stamp,updatedAt:stamp};
 const proof='abcdef12', delivered={...parcel,status:'delivered',revision:6};
 try {
  fixture([{...parcel,handoffCode:proof}]);
  assert.deepEqual(await api.captainParcels(browser),[{...parcel,handoffCode:proof}]);
  for(const invalid of [parcel,{...parcel,handoffCode:'invalid'},{...parcel,captainPersonId:null,handoffCode:proof}]){
   fixture([invalid]); await assert.rejects(api.captainParcels(browser),rejected(503));
  }
  fixture([{...parcel,handoffCode:proof}]);
  await assert.rejects(api.customerParcels(browser),rejected(503));
  const requests=fixture(delivered);
  await assert.rejects(api.confirmCustomerParcelDelivery(browser,7,5,'invalid'),rejected(400));
  assert.equal(requests.length,0);
  assert.deepEqual(await api.confirmCustomerParcelDelivery(browser,7,5,proof),delivered);
  assert.equal(requests.length,1);
  for(const invalid of [{...delivered,id:8},{...delivered,revision:7},{...delivered,status:'in_transit'},
   {...delivered,handoffCode:proof}]){
   fixture(invalid); await assert.rejects(api.confirmCustomerParcelDelivery(browser,7,5,proof),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('ride fare commands validate consent and quote receipts', async () => {
 const api=client('browser');
 const session={mode:'browser'};
 const original=global.fetch;
 const base={id:7,customerPersonId:2,captainPersonId:null,pickupAreaId:1,pickupAddress:'أ',
  dropoffAreaId:2,dropoffAddress:'ب',vehicleClass:'economy',status:'requested',
  fareMinor:1500,fareCurrency:'YER',fareApproved:false,revision:2,
  createdAt:'2026-12-19T00:00:00Z',updatedAt:'2026-12-19T00:00:00Z'};
 const reply=body=>{global.fetch=async()=>new Response(JSON.stringify(body),{status:200,headers:{'Content-Type':'application/json'}})};
 try {
  reply(base);
  assert.deepEqual(await api.quoteOperatorRide(session,7,1,1500,'YER'),base);
  reply({...base,fareApproved:true,revision:3});
  assert.equal((await api.approveCustomerRideFare(session,7,2)).fareApproved,true);
  reply({...base,id:8,fareApproved:true,revision:3});
  await assert.rejects(api.approveCustomerRideFare(session,7,2),rejected(503));
  reply({...base,fareMinor:1600});
  await assert.rejects(api.quoteOperatorRide(session,7,1,1500,'YER'),rejected(503));
  let sent=false;
  global.fetch=async()=>{sent=true;throw Error('unexpected request')};
  await assert.rejects(api.quoteOperatorRide(session,7,1,-1,'YER'),rejected(400));
  await assert.rejects(api.approveCustomerRideFare(session,7,0),rejected(400));
  assert.equal(sent,false);
 } finally {global.fetch=original}
});

test('wallet ownership changes validate scope, intent and review receipts',async()=>{
 const api=client('browser'),s={mode:'browser'};
 const id='e1111111-1111-4111-8111-111111111111';
 const wallet='e2222222-2222-4222-8222-222222222222';
 const body={requestId:id,provider:'synthetic-a',walletReference:wallet};
 const pending={...body,personId:5,status:'pending',reason:'',expectedVersion:0,version:null,reviewedAt:null};
 const approved={...pending,status:'approved',reason:'تم التحقق',version:1,reviewedAt:'2026-12-22T03:00:00Z'};
 try{
  let calls=fixture(pending);
  assert.deepEqual(await api.requestWalletChange(s,body),pending);
  assert.equal(calls[0].method,'POST');assert.deepEqual(await calls[0].json(),body);
  fixture(pending);assert.deepEqual(await api.customerWalletChange(s,id),pending);
  fixture([pending]);assert.deepEqual(await api.customerWalletChanges(s),[pending]);
  fixture([pending,pending]);await assert.rejects(api.customerWalletChanges(s),rejected(503));
  fixture([approved]);assert.deepEqual(await api.customerWalletChanges(s),[approved]);
  fixture([pending]);assert.deepEqual(await api.operatorWalletChanges(s),[pending]);
  fixture([approved]);await assert.rejects(api.operatorWalletChanges(s),rejected(503));
  fixture(approved);assert.deepEqual(await api.operatorWalletChange(s,id),approved);
  fixture({...approved,requestId:wallet});await assert.rejects(api.operatorWalletChange(s,id),rejected(503));
  fixture(approved);
  assert.deepEqual(await api.reviewWalletChange(s,{requestId:id,decision:'approve',reason:'تم التحقق'}),approved);
  for(const bad of [{...approved,version:4},{...approved,reason:''},{...approved,reviewedAt:'invalid'},
   {...approved,requestId:wallet},{...approved,extra:true}]){
   fixture(bad);await assert.rejects(api.reviewWalletChange(s,{requestId:id,decision:'approve',reason:'تم التحقق'}),rejected(503));
  }
  calls=fixture(pending);
  await assert.rejects(api.requestWalletChange(s,{...body,walletReference:'bad'}),rejected(400));
  await assert.rejects(api.reviewWalletChange(s,{requestId:id,decision:'approve',reason:' '}),rejected(400));
  assert.equal(calls.length,0);
  fixture({code:'forbidden'},403);
  await assert.rejects(api.operatorWalletChanges(s),rejected(403));
 }finally{global.fetch=originalFetch}
});

test('Merchant wallet changes require an account-scoped receipt',async()=>{
 const api=client('browser'),s={mode:'browser'};
 const requestId='e1111111-1111-4111-8111-111111111111';
 const walletReference='e2222222-2222-4222-8222-222222222222';
 const body={requestId,provider:'synthetic-a',walletReference};
 const pending={...body,personId:5,merchantId:101,status:'pending',reason:'',expectedVersion:0,version:null,reviewedAt:null};
 const approved={...pending,status:'approved',reason:'تم التحقق',version:1,reviewedAt:'2026-12-22T03:00:00Z'};
 try{
  const calls=fixture(pending);
  assert.deepEqual(await api.requestMerchantWalletChange(s,body),pending);
  assert.equal(new URL(calls[0].url).pathname,'/merchant/wallet-changes');
  fixture(pending);assert.deepEqual(await api.merchantWalletChange(s,requestId),pending);
  fixture([approved]);assert.deepEqual(await api.merchantWalletChanges(s),[approved]);
  fixture([{...pending,merchantId:0}]);await assert.rejects(api.merchantWalletChanges(s),rejected(503));
  fixture([pending,{...pending,merchantId:102,provider:'synthetic-b'}]);await assert.rejects(api.merchantWalletChanges(s),rejected(503));
  fixture([approved]);await assert.rejects(api.operatorMerchantWalletChanges(s),rejected(503));
  fixture(approved);assert.deepEqual(await api.operatorMerchantWalletChange(s,requestId),approved);
  fixture(approved);assert.deepEqual(await api.reviewMerchantWalletChange(s,{requestId,decision:'approve',reason:'تم التحقق'}),approved);
  const {merchantId,...customer}=pending;
  fixture(customer);await assert.rejects(api.merchantWalletChange(s,requestId),rejected(503));
  fixture(pending);await assert.rejects(api.customerWalletChange(s,requestId),rejected(503));
 }finally{global.fetch=originalFetch;}
});

test('Captain wallet changes use Captain routes and validate review receipts',async()=>{
 const api=client('browser'),s={mode:'browser'};
 const requestId='e1111111-1111-4111-8111-111111111111';
 const walletReference='e2222222-2222-4222-8222-222222222222';
 const body={requestId,provider:'synthetic-a',walletReference};
 const pending={...body,personId:5,status:'pending',reason:'',expectedVersion:0,version:null,reviewedAt:null};
 const approved={...pending,status:'approved',reason:'تم التحقق',version:1,reviewedAt:'2026-12-22T03:00:00Z'};
 try{
  const calls=fixture(pending);
  assert.deepEqual(await api.requestCaptainWalletChange(s,body),pending);
  assert.equal(new URL(calls[0].url).pathname,'/captain/wallet-changes');
  fixture(pending);assert.deepEqual(await api.captainWalletChange(s,requestId),pending);
  fixture([approved]);assert.deepEqual(await api.captainWalletChanges(s),[approved]);
  fixture([pending,pending]);await assert.rejects(api.captainWalletChanges(s),rejected(503));
  fixture([approved]);await assert.rejects(api.operatorCaptainWalletChanges(s),rejected(503));
  fixture(approved);assert.deepEqual(await api.operatorCaptainWalletChange(s,requestId),approved);
  fixture(approved);assert.deepEqual(await api.reviewCaptainWalletChange(s,{requestId,decision:'approve',reason:'تم التحقق'}),approved);
  fixture({...approved,reason:'different'});
  await assert.rejects(api.reviewCaptainWalletChange(s,{requestId,decision:'approve',reason:'تم التحقق'}),rejected(503));
  fixture({...pending,merchantId:101});await assert.rejects(api.captainWalletChange(s,requestId),rejected(503));
  const noCalls=fixture(pending);
  await assert.rejects(api.requestCaptainWalletChange(s,{...body,requestId:'invalid'}),rejected(400));
  await assert.rejects(api.reviewCaptainWalletChange(s,{requestId,decision:'approve',reason:' '}),rejected(400));
  assert.equal(noCalls.length,0);
 }finally{global.fetch=originalFetch;}
});

test('Merchant payouts bind consent to the destination version and validate recovery receipts',async()=>{
 const api=client('browser'),s={mode:'browser'};
 const requestId='e1111111-1111-4111-8111-111111111111';
 const walletReference='e2222222-2222-4222-8222-222222222222';
 const destination={provider:'synthetic-a',walletReference,bindingVersion:0};
 const input={requestId,provider:'synthetic-a',currency:'YER',amountMinor:1250,bindingVersion:0};
 const pending={...input,merchantId:12,personId:5,walletReference,status:'pending',reason:'',holdEntryId:31,settlementEntryId:null,reviewedAt:null};
 const approved={...pending,status:'approved',reason:'تم التحقق',reviewedAt:'2026-12-22T03:00:00Z'};
 const confirmed={...approved,status:'confirmed',settlementEntryId:32};
 try{
  fixture([destination]);assert.deepEqual(await api.merchantPayoutDestinations(s),[destination]);
  fixture([destination,destination]);await assert.rejects(api.merchantPayoutDestinations(s),rejected(503));
  const calls=fixture(pending);assert.deepEqual(await api.requestMerchantPayout(s,input),pending);
  assert.equal(new URL(calls[0].url).pathname,'/merchant/payouts');
  assert.deepEqual(await calls[0].json(),input);
  fixture({...pending,bindingVersion:1});await assert.rejects(api.requestMerchantPayout(s,input),rejected(503));
  fixture(pending);assert.deepEqual(await api.merchantPayout(s,requestId),pending);
  const cancellationCalls=fixture({requestId,cancelled:true});
  assert.deepEqual(await api.cancelMerchantPayout(s,requestId),{requestId,cancelled:true});
  assert.equal(new URL(cancellationCalls[0].url).pathname,`/merchant/payouts/${requestId}/cancel`);
  fixture({requestId,cancelled:false});assert.deepEqual(await api.cancelMerchantPayout(s,requestId),{requestId,cancelled:false});
  fixture({requestId:walletReference,cancelled:true});await assert.rejects(api.cancelMerchantPayout(s,requestId),rejected(503));

  fixture([pending]);assert.deepEqual(await api.merchantPayouts(s),[pending]);
  fixture([pending,{...pending,requestId:walletReference,merchantId:13}]);
  await assert.rejects(api.merchantPayouts(s),rejected(503));
  fixture([approved]);assert.deepEqual(await api.operatorPayouts(s),[approved]);
  fixture(approved);assert.deepEqual(await api.operatorPayout(s,requestId),approved);
  fixture(approved);assert.deepEqual(await api.reviewPayout(s,requestId,{decision:'approve',reason:'تم التحقق'}),approved);
  fixture(confirmed);assert.deepEqual(await api.reconcilePayout(s,requestId),confirmed);
  for(const bad of [{...confirmed,settlementEntryId:null},{...confirmed,holdEntryId:0},{...confirmed,extra:true},
   {...confirmed,reviewedAt:'invalid'},{...confirmed,status:['confirmed']},{...confirmed,requestId:walletReference}]){
   fixture(bad);await assert.rejects(api.operatorPayout(s,requestId),rejected(503));
  }
  const noCalls=fixture(pending);
  await assert.rejects(api.requestMerchantPayout(s,{...input,bindingVersion:-1}),rejected(400));
  await assert.rejects(api.reviewPayout(s,requestId,{decision:'approve',reason:' '}),rejected(400));
  assert.equal(noCalls.length,0);
 }finally{global.fetch=originalFetch;}
});

test('Captain earnings and policy readback reject malformed or changed financial evidence',async()=>{
 const api=client('native'),session={mode:'native',token:'synthetic-session'};
 const id='12345678-1234-4234-8234-123456789012';
 const policy={requestId:id,version:1,currency:'YER',amountMinor:100,funding:'platform',approvedAt:'2026-12-22T00:00:00Z'};
 const pending={orderId:1,assignmentRevision:2,currency:'YER',amountMinor:100,policyVersion:1};
 const receipt={...pending,entryId:3,confirmedAt:'2026-12-22T00:00:00Z'};
 try{
  fixture({balances:[{currency:'YER',confirmedMinor:100,codReservedMinor:50,availableMinor:50}],receipts:[receipt],pending:[]});
  assert.equal((await api.captainEarnings(session)).receipts[0].entryId,3);
  fixture({balances:[{currency:'YER',confirmedMinor:100,codReservedMinor:101,availableMinor:0}],receipts:[],pending:[]});
  await assert.rejects(api.captainEarnings(session),rejected(503));
  fixture({balances:[],receipts:[receipt],pending:[pending]});
  await assert.rejects(api.captainEarnings(session),rejected(503));
  fixture(policy);
  assert.deepEqual(await api.approveCaptainPayPolicy(session,{requestId:id,currency:'YER',amountMinor:100}),policy);
  fixture({...policy,amountMinor:101});
  await assert.rejects(api.approveCaptainPayPolicy(session,{requestId:id,currency:'YER',amountMinor:100}),rejected(503));
  const calls=fixture(policy);
  await assert.rejects(api.approveCaptainPayPolicy(session,{requestId:id,currency:'YER',amountMinor:0}),rejected(400));
  assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch;}
});

test('legacy Captain pay resolution preserves the exact reviewed intent',async()=>{
 const api=client('native'),session={mode:'native',token:'synthetic-session'};
 const input={requestId:'12345678-1234-4234-8234-123456789012',orderId:1,assignmentRevision:2,policyVersion:3,reason:'Verified'};
 const receipt={...input,captainId:4,resolvedAt:'2026-12-22T00:00:00Z'};
 try{
  fixture(receipt);
  assert.deepEqual(await api.resolveCaptainLegacyPay(session,input),receipt);
  fixture({...receipt,policyVersion:9});
  await assert.rejects(api.resolveCaptainLegacyPay(session,input),rejected(503));
  const calls=fixture(receipt);
  await assert.rejects(api.resolveCaptainLegacyPay(session,{...input,reason:' '}),rejected(400));
  assert.equal(calls.length,0);
  fixture([{orderId:1,assignmentRevision:2,captainId:4,currency:'YER',stage:['assigned']}]);
  await assert.rejects(api.captainLegacyPay(session),rejected(503));
 }finally{global.fetch=originalFetch;}
});

test('Captain payouts bind the approved destination and reject changed evidence',async()=>{
 const api=client('browser'),s={mode:'browser'};
 const requestId='e1111111-1111-4111-8111-111111111111';
 const walletReference='e2222222-2222-4222-8222-222222222222';
 const input={requestId,provider:'synthetic-a',currency:'YER',amountMinor:1250,bindingVersion:0};
 const pending={...input,captainId:12,personId:5,walletReference,status:'pending',reason:'',holdEntryId:31,settlementEntryId:null,reviewedAt:null};
 const approved={...pending,status:'approved',reason:'Verified',reviewedAt:'2026-12-22T03:00:00Z'};
 const confirmed={...approved,status:'confirmed',settlementEntryId:32};
 try{
  fixture([{provider:'synthetic-a',walletReference,bindingVersion:0}]);
  assert.equal((await api.captainPayoutDestinations(s))[0].walletReference,walletReference);
  const calls=fixture(pending);assert.deepEqual(await api.requestCaptainPayout(s,input),pending);
  assert.equal(new URL(calls[0].url).pathname,'/captain/payouts');
  fixture({...pending,bindingVersion:1});await assert.rejects(api.requestCaptainPayout(s,input),rejected(503));
  fixture({...pending,merchantId:12});await assert.rejects(api.captainPayout(s,requestId),rejected(503));
  fixture([pending,{...pending,requestId:walletReference,captainId:13}]);
  await assert.rejects(api.captainPayouts(s),rejected(503));
  fixture([approved]);assert.deepEqual(await api.captainPayoutQueue(s),[approved]);
  fixture(approved);assert.deepEqual(await api.reviewCaptainPayout(s,requestId,{decision:'approve',reason:'Verified'}),approved);
  fixture(confirmed);assert.deepEqual(await api.reconcileCaptainPayout(s,requestId),confirmed);
  fixture({requestId,cancelled:true});assert.deepEqual(await api.cancelCaptainPayout(s,requestId),{requestId,cancelled:true});
  const noCalls=fixture(pending);
  await assert.rejects(api.requestCaptainPayout(s,{...input,amountMinor:0}),rejected(400));
  await assert.rejects(api.reviewCaptainPayout(s,requestId,{decision:'approve',reason:' '}),rejected(400));
  assert.equal(noCalls.length,0);
 }finally{global.fetch=originalFetch;}
});

test('inspected wallet refund binds the exact evidence and rejects mixed funding or private readback',async()=>{
 const api=client('native'),s={mode:'native',token:'synthetic-session'};
 const requestId='12345678-1234-4234-8234-123456789012',version='a'.repeat(64);
 const preview={status:'eligible',orderId:11,itemId:12,currency:'YER',amountMinor:100,walletMinor:100,
  cashMinor:0,merchantMinor:95,platformMinor:5,holdEntryId:21,settlementEntryId:22,evidenceVersion:version};
 const input={requestId,version,reason:'full_return_verified'};
 const receipt={...preview,status:'recorded',requestId,refundEntryId:23,reason:input.reason,recordedAt:'2026-12-22T00:00:00Z'};
 const readback={status:'recorded',orderId:11,itemId:12,currency:'YER',amountMinor:100,refundEntryId:23,recordedAt:receipt.recordedAt};
 try{
  fixture(preview);assert.deepEqual(await api.operatorInspectedWalletRefund(s,11,12),preview);
  for(const bad of [{...preview,walletMinor:99},{...preview,cashMinor:1},{...preview,platformMinor:6},
   {...preview,orderId:13},{...preview,settlementEntryId:21},{...preview,extra:true}]){
   fixture(bad);await assert.rejects(api.operatorInspectedWalletRefund(s,11,12),rejected(503));
  }
  fixture(receipt);assert.deepEqual(await api.recordInspectedWalletRefund(s,11,12,input),receipt);
  fixture({...receipt,evidenceVersion:'b'.repeat(64)});
  await assert.rejects(api.recordInspectedWalletRefund(s,11,12,input),rejected(503));
  fixture(readback);assert.deepEqual(await api.customerInspectedWalletRefund(s,11,12),readback);
  fixture(readback);assert.deepEqual(await api.merchantInspectedWalletRefund(s,11,12),readback);
  fixture({...readback,requestId});await assert.rejects(api.merchantInspectedWalletRefund(s,11,12),rejected(503));
  const calls=fixture(receipt);
  await assert.rejects(api.recordInspectedWalletRefund(s,11,12,{...input,reason:'other'}),rejected(400));
  assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch;}
});

test('shipment lot pages validate provenance, ordering and untracked quantity',async()=>{
 const api=client('browser'),shipmentId='11111111-1111-4111-8111-111111111111';
 const lot={lotId:'22222222-2222-4222-8222-222222222222',code:'A',unit:'piece',expiresOn:null,quantity:2};
 const page={shipmentId,lots:[lot],untracked:1,next:null};
 try{
  fixture(page);assert.deepEqual(await api.stockShipmentLots(browser,7,8,shipmentId),page);
  for(const bad of [{...page,shipmentId:lot.lotId},{...page,lots:[lot,lot]},{...page,untracked:-1},
   {...page,lots:[{...lot,expiresOn:'2026-02-31'}]},{...page,next:lot.lotId}]){
   fixture(bad);await assert.rejects(api.stockShipmentLots(browser,7,8,shipmentId),rejected(503));
  }
  const calls=fixture({});await assert.rejects(api.stockShipmentLots(browser,7,8,'bad'),rejected(400));assert.equal(calls.length,0);
  const input={requestId:shipmentId,action:'receive',shipmentId,quantity:1,reference:'arrival',lotId:lot.lotId};
  const invalid=fixture({});
  for(const body of [{...input,untracked:true},{...input,lotId:'bad'},{...input,lotId:undefined,untracked:false}]){
   await assert.rejects(api.recordStockShipment(browser,7,8,body),rejected(400));
  }
  assert.equal(invalid.length,0);
 }finally{global.fetch=originalFetch}
});

test('lot count validates the allocation basis and immutable receipt',async()=>{
 const api=client('browser'),stock='11111111-1111-4111-8111-111111111111',
  lot='22222222-2222-4222-8222-222222222222',request='33333333-3333-4333-8333-333333333333';
 const page={stockId:stock,unit:'piece',branchId:null,expectedMovement:'12',blocked:false,
  untracked:{available:1,held:'0'},lots:[{lotId:lot,code:'A',unit:'piece',expiresOn:null,available:0,held:'2'}],next:null};
 const input={requestId:request,expectedMovement:'12',lotId:lot,physicalQty:3};
 const receipt={requestId:request,storeId:7,itemId:8,stockId:stock,lotId:lot,expectedMovement:'12',
  physicalQty:3,held:2,availableBefore:0,availableAfter:1,unit:'piece'};
 try{
  fixture(page);assert.deepEqual(await api.stockLotCountPage(browser,7,8,stock),page);
  for(const bad of [{...page,stockId:lot},{...page,expectedMovement:'0'},{...page,untracked:{available:1,held:'-1'}},
   {...page,lots:[...page.lots,...page.lots]},{...page,lots:[{...page.lots[0],expiresOn:'2026-02-31'}]}]){
   fixture(bad);await assert.rejects(api.stockLotCountPage(browser,7,8,stock),rejected(503));
  }
  fixture(receipt);assert.deepEqual(await api.countStockLot(browser,7,8,stock,input),receipt);
  for(const bad of [{...receipt,lotId:null},{...receipt,held:1},{...receipt,expectedMovement:'13'}]){
   fixture(bad);await assert.rejects(api.countStockLot(browser,7,8,stock,input),rejected(503));
  }
  const calls=fixture({});await assert.rejects(api.countStockLot(browser,7,8,stock,{...input,physicalQty:-1}),rejected(400));
  assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch}
});

test('product categories validate responses, revisions and bounded suggestions',async()=>{
 const api=client('browser'),rid='12345678-abcd-4000-8000-123456789abc';
 const category={id:4,nameAr:'حبوب',nameEn:'Grains',aliases:['أرز'],active:true,revision:'1',parentId:null,sortOrder:10,icon:'grid'};
 const {id,revision,...fields}=category;
 const suggestion={id,nameAr:category.nameAr,nameEn:category.nameEn};
 try{
  let calls=fixture([category]);
  assert.deepEqual(await api.operatorProductCategories(browser,3),[category]);
  assert.equal(new URL(calls[0].url).searchParams.get('after'),'3');
  for(const value of [null,{},[category,category],[{...category,id:0}],[{...category,revision:'0'}],
   [{...category,aliases:Array(9).fill('أرز')}],[{...category,active:null}],[{...category,icon:'invalid'}],[{...category,parentId:0}]]){
   fixture(value);await assert.rejects(api.operatorProductCategories(browser),rejected(503));
  }
  calls=fixture(category);
  assert.deepEqual(await api.createOperatorProductCategory(browser,{...fields,requestId:rid}),category);
  assert.equal(calls[0].method,'POST');
  fixture({...category,nameAr:'آخر'});
  await assert.rejects(api.createOperatorProductCategory(browser,{...fields,requestId:rid}),rejected(503));
  fixture({...category,revision:'2',active:false});
  assert.equal((await api.updateOperatorProductCategory(browser,id,{...fields,revision,active:false})).revision,'2');
  fixture({revision:'2'});assert.equal(await api.assignOperatorProductCategory(browser,9,'1',id),'2');
  fixture([[suggestion],[]]);
  assert.deepEqual(await api.suggestStoreProductCategories(browser,7,['أرز','خبز']),[[suggestion],[]]);
  for(const bad of [[],[[suggestion,suggestion]],[null],[[{...suggestion,id:0}]],[[...Array(4).fill(suggestion)]]]){
   fixture(bad);await assert.rejects(api.suggestStoreProductCategories(browser,7,['أرز']),rejected(503));
  }
  calls=fixture({});
  for(const call of [()=>api.operatorProductCategories(browser,-1),()=>api.createOperatorProductCategory(browser,{...fields,requestId:'bad'}),
   ()=>api.updateOperatorProductCategory(browser,0,{...fields,revision}),()=>api.assignOperatorProductCategory(browser,9,'0',id),
   ()=>api.suggestStoreProductCategories(browser,7,[]),()=>api.suggestStoreProductCategories(browser,7,Array(101).fill('أرز'))]){
   await assert.rejects(call(),rejected(400));
  }
  assert.equal(calls.length,0);
  fixture({},403);await assert.rejects(api.operatorProductCategories(browser),rejected(403));
 }finally{global.fetch=originalFetch}
});

test('public fixed pack comparisons validate exact optional prices',async()=>{
 const api=client('browser');
 const offer={id:2,storeId:7,title:'أرز',unit:'عبوة 250 غ',priceMinor:300,currency:'YER',stockQty:2};
 const read=()=>api.searchStoreOffers(7,'أرز');
 try{
  for(const comparisonPrice of [{kind:'mass',priceMinor:1200},{kind:'volume',priceMinor:0},{kind:'length',priceMinor:1}]){
   fixture([{...offer,comparisonPrice}]);
   assert.deepEqual((await read())[0].comparisonPrice,comparisonPrice);
  }
  for(const comparisonPrice of [null,{kind:['mass'],priceMinor:1},{kind:'mass',priceMinor:-1},
   {kind:'mass',priceMinor:1.5},{kind:'mass',priceMinor:1,extra:true}]){
   fixture([{...offer,comparisonPrice}]);
   await assert.rejects(read(),rejected(503));
  }
  fixture([offer]); assert.equal((await read())[0].comparisonPrice,undefined);
 }finally{global.fetch=originalFetch}
});

test('Store sections accept only the supported permutation and move within bounds',()=>{
 const {validStoreAppearance,storeSections,sameStoreAppearance,moveStoreSection}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 const legacy={template:'classic',accent:'#176344'};
 assert.equal(validStoreAppearance(legacy),true);
 assert.deepEqual(storeSections(legacy),['campaigns','bundles']);
 const moved=moveStoreSection(legacy,'bundles',-1);
 assert.deepEqual(moved.sections,['bundles','campaigns']);
 assert.equal(validStoreAppearance(moved),true);
 assert.equal(sameStoreAppearance(legacy,{...legacy,sections:['campaigns','bundles']}),true);
 assert.equal(sameStoreAppearance(legacy,moved),false);
 assert.equal(sameStoreAppearance(legacy,{...legacy,accent:'#2455E6'}),false);
 assert.equal(moveStoreSection(moved,'bundles',-1),moved);
 for(const sections of [null,[],['bundles','bundles'],['campaigns','other'],['campaigns','bundles','other']])
  assert.equal(validStoreAppearance({...legacy,sections}),false);
 assert.equal(validStoreAppearance({...legacy,extra:true}),false);
});

test('draft coupon preview uses the private owner endpoint and rejects invalid synthetic inputs',async()=>{
 const api=client('browser'),session={mode:'browser'};
 const coupon={code:'DRAFT',title:'خصم',discountType:'percent_bps',discountValue:1000,minSubtotalMinor:0,active:true};
 try{
  const requests=fixture({valid:true,discountMinor:100,finalSubtotalMinor:900,fundingSource:'merchant'});
  await assert.rejects(api.previewStoreCoupon(session,5,coupon,0,'YER'),rejected(400));
  await assert.rejects(api.previewStoreCoupon(session,5,coupon,1000,'yer'),rejected(400));
  assert.equal(requests.length,0);
  const result=await api.previewStoreCoupon(session,5,coupon,1000,'YER');
  assert.equal(result.discountMinor,100);
  assert.equal(requests.length,1);
  assert.equal(new URL(requests[0].url).pathname,'/stores/5/coupons/preview');
  assert.deepEqual(await requests[0].json(),{coupon,subtotalMinor:1000,currency:'YER'});
 }finally{global.fetch=originalFetch}
});

test('marketplace barcode pages validate the code and ordered public offers',async()=>{
 try{
  const row={id:11,storeId:7,title:'أرز',unit:'كيلو',priceMinor:250,currency:'YER',stockQty:3};
  const api=client('browser'),requests=fixture([row,{...row,id:12,storeId:8}]);
  assert.deepEqual((await api.marketplaceBarcode('00000000000017',10)).map(x=>x.storeId),[7,8]);
  assert.equal(new URL(requests[0].url).searchParams.get('gtin'),'00000000000017');
  assert.equal(new URL(requests[0].url).searchParams.get('afterId'),'10');
  await assert.rejects(api.marketplaceBarcode('00000000000018'),rejected(400));
  await assert.rejects(api.marketplaceBarcode('00000000000017',-1),rejected(400));
  for(const rows of [[row],[{...row,id:12},{...row,id:12}],Array.from({length:25},(_,i)=>({...row,id:i+12}))]){
   fixture(rows);await assert.rejects(api.marketplaceBarcode('00000000000017',11),rejected(503));
  }
  fixture([]);assert.deepEqual(await api.marketplaceBarcode('00000000000017'),[]);
 }finally{global.fetch=originalFetch}
});

test('Store order summary validates scope, freshness and exact counts',async()=>{
 try{
  const api=client('browser'),s={mode:'browser'};
  const summary={storeId:7,asOf:'2026-12-23T12:00:00Z',pending:25,accepted:2,ready:1};
  const requests=fixture(summary);
  assert.deepEqual(await api.storeOrderSummary(s,7),summary);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/orders/summary');
  for(const invalid of [{...summary,storeId:8},{...summary,pending:-1},{...summary,asOf:'bad'},
   {...summary,ready:1.5},{...summary,pending:Number.MAX_SAFE_INTEGER}]){
   fixture(invalid);await assert.rejects(api.storeOrderSummary(s,7),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('Merchant pending page rejects orders that no longer await acceptance',async()=>{
 const api=client('native');
 const row={id:19,storeId:7,revision:'1',status:'pending',currency:'YER',totalMinor:450,
  items:[{itemId:3,title:'Pack',unit:'piece',unitPriceMinor:450,quantity:1,lineTotalMinor:450}]};
 try{
  const calls=fixture({items:[row],more:false});
  assert.deepEqual((await api.storeOrderPage(native,7,'pending')).items,[row]);
  assert.equal(new URL(calls[0].url).searchParams.get('state'),'pending');
  fixture({items:[{...row,status:'accepted'}],more:false});
  await assert.rejects(api.storeOrderPage(native,7,'pending'),rejected(503));
  fixture({items:[{...row,storeId:8}],more:false});
  await assert.rejects(api.storeOrderPage(native,7,'pending'),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('parcel policies preserve committed restrictions and verify publication receipts',async()=>{
 const api=client('native'),at='2026-12-24T00:00:00Z',key='12345678-1234-4234-8234-123456789abc';
 const rules={allowedItemTypes:['documents','food'],allowedSizeClasses:['small'],maxWeightGrams:1500,returnReasons:[]};
 const policy={version:3,...rules,publishedAt:at};
 const input={requestId:key,expectedVersion:2,...rules};
 try{
  fixture(null);assert.equal(await api.customerParcelPolicy(native),null);
  fixture(policy);
  assert.deepEqual(await api.publishOperatorParcelPolicy(native,{...input,allowedItemTypes:['food','documents']}),policy);
  const calls=fixture(policy);
  await assert.rejects(api.publishOperatorParcelPolicy(native,{...input,allowedItemTypes:[]}),rejected(400));
  assert.equal(calls.length,0);
  fixture({...policy,maxWeightGrams:2000});
  await assert.rejects(api.publishOperatorParcelPolicy(native,input),rejected(503));
  const parcel={id:7,customerPersonId:3,pickupAreaId:1,pickupAddress:'A',dropoffAreaId:2,dropoffAddress:'B',
   recipientName:'Test',parcelDescription:'Test',operatorNote:'',status:'requested',revision:1,createdAt:at,updatedAt:at,
   parcelPolicyVersion:3,parcelPolicyReturnReasons:[]};
  fixture([parcel]);assert.deepEqual(await api.customerParcels(native),[parcel]);
  for(const invalid of [{parcelPolicyVersion:null},{parcelPolicyReturnReasons:null},
   {parcelPolicyReturnReasons:['unknown']},{parcelPolicyReturnReasons:['other','other']}]) {
   fixture([{...parcel,...invalid}]);await assert.rejects(api.customerParcels(native),rejected(503));
  }
 }finally{global.fetch=originalFetch}
});

test('order payment sends reviewed terms and reads only the exact durable attempt',async()=>{
 const api=client('browser'),scope='a'.repeat(64);
 const requestId='11111111-1111-4111-8111-111111111111';
 const order={id:8,revision:'3',status:'pending',paymentStatus:'unpaid',totalMinor:125,currency:'YER'};
 const absent={orderId:8,requestId,state:'absent',terms:null,holdEntryId:null,releaseEntryId:null,settlementEntryId:null};
 const terms={revision:'3',totalMinor:125,currency:'YER'};
 const held={...absent,state:'held',terms,holdEntryId:11};
 const receipt={entryId:11,referenceType:'order_hold',referenceId:8,amountMinor:125,currency:'YER'};
 const calls=[];
 let result=absent,status=200;
 try{
  global.fetch=async request=>{
   calls.push(request);
   const path=new URL(request.url).pathname;
   if(path==='/stores')return Response.json([],{headers:{'X-Merchant-Context':scope}});
   assert.equal(request.headers.get('X-Merchant-Context'),scope);
   if(request.method==='POST'){
    assert.equal(path,'/orders/8/pay');
    assert.deepEqual(await request.json(),{requestId,terms});
    return Response.json(receipt);
   }
   assert.equal(path,'/orders/8/payment-attempts/'+requestId);
   return Response.json(result,{status});
  };
  await assert.rejects(api.customerOrderPaymentAttempt(browser,8,requestId),rejected(400));
  await api.list(browser);
  await api.pay(browser,order,requestId);
  assert.deepEqual(await api.customerOrderPaymentAttempt(browser,8,requestId),absent);
  for(result of [held,{...held,state:'released',releaseEntryId:12},{...held,state:'settled',settlementEntryId:12}]){
   assert.deepEqual(await api.customerOrderPaymentAttempt(browser,8,requestId),result);
  }
  for(result of [{...absent,orderId:9},{...absent,requestId:'22222222-2222-4222-8222-222222222222'},
   {...absent,terms}, {...held,terms:{...terms,revision:'01'}},{...held,terms:{...terms,totalMinor:0}},
   {...held,terms:{...terms,extra:true}},{...held,releaseEntryId:12},
   {...held,state:'released',releaseEntryId:11},{...held,state:'settled',settlementEntryId:null},
   {...held,extra:true},{...absent,holdEntryId:undefined}]){
   await assert.rejects(api.customerOrderPaymentAttempt(browser,8,requestId),rejected(503));
  }
  for(status of [401,403,404,503]){
   await assert.rejects(api.customerOrderPaymentAttempt(browser,8,requestId),rejected(status));
  }
  const count=calls.length;
  for(const invalid of [{...order,revision:'9223372036854775808'},{...order,totalMinor:0},{...order,currency:'yer'}]){
   await assert.rejects(api.pay(browser,invalid,requestId),rejected(400));
  }
  await assert.rejects(api.pay(browser,order,'00000000-0000-0000-0000-000000000000'),rejected(400));
  await assert.rejects(api.customerOrderPaymentAttempt(browser,8,'invalid'),rejected(400));
  assert.equal(calls.length,count);
 }finally{global.fetch=originalFetch}
});

test('Store stock priorities preserve scope, evidence and deterministic order',async()=>{
 const api=client('native');
 const performance={storeId:7,days:7,from:'2026-12-01T00:00:00Z',until:'2026-12-08T00:00:00Z',
  counts:{pending:0,accepted:0,ready:0,completed:9,cancelled:0,rejected:0},
  completedSales:[{currency:'YER',orderCount:9,totalMinor:1000}],
  topItems:[{itemId:1,title:'خبز',unit:'رغيف',quantity:9,orderCount:9},
   {itemId:2,title:'ماء',unit:'زجاجة',quantity:7,orderCount:7}]};
 const a={itemId:1,title:'خبز',unit:'رغيف',stockQty:2,orderCount:9,attention:'low'};
 const b={itemId:2,title:'ماء',unit:'زجاجة',stockQty:0,orderCount:7,attention:'empty'};
 const result={performance,priorities:[b,a]};
 try{
  const calls=fixture(result);
  assert.deepEqual(await api.storeStockPriorities(native,7,7),result);
  assert.equal(new URL(calls[0].url).pathname,'/stores/7/stock-priorities');
  for(const invalid of [
   {...result,performance:{...performance,storeId:8}},
   {...result,priorities:[a,b]}, {...result,priorities:[b,b]},
   {...result,priorities:[{...b,stockQty:1}]},
   {...result,priorities:[{...a,orderCount:8}]},
   {...result,priorities:[{...a,title:'تغير'}]},
   {...result,priorities:[{...a,extra:true}]}, {...result,extra:true}
  ]){
   fixture(invalid);await assert.rejects(api.storeStockPriorities(native,7,7),rejected(503));
  }
  fixture({code:'not_found'},404);
  await assert.rejects(api.storeStockPriorities(native,7,7),rejected(404));
  const blocked=fixture(result);
  await assert.rejects(api.storeStockPriorities(native,0,7),rejected(400));
  await assert.rejects(api.storeStockPriorities(native,7,1),rejected(400));
  assert.equal(blocked.length,0);
 }finally{global.fetch=originalFetch}
});

test('Store order attention validates scope, bounded priority and recovery',async()=>{
 const api=client('browser'),session={mode:'browser'};
 const attention={storeId:7,asOf:'2026-12-25T12:00:00Z',more:false,
  items:[{orderId:2,reason:'accept'},{orderId:9,reason:'accept'},{orderId:1,reason:'report'}]};
 try{
  const requests=fixture(attention);
  assert.deepEqual(await api.storeOrderAttention(session,7),attention);
  assert.equal(new URL(requests[0].url).pathname,'/stores/7/orders/attention');
  await assert.rejects(api.storeOrderAttention(session,0),rejected(400));
  for(const invalid of [{...attention,storeId:8},{...attention,asOf:'bad'},{...attention,more:true},
   {...attention,items:null},{...attention,items:[{orderId:1,reason:'unknown'}]},
   {...attention,items:[{orderId:1,reason:'accept'},{orderId:1,reason:'report'}]},
   {...attention,items:[{orderId:2,reason:'report'},{orderId:3,reason:'accept'}]},
   {...attention,items:[{orderId:9,reason:'accept'},{orderId:2,reason:'accept'}]},
   {...attention,items:Array.from({length:6},(_,i)=>({orderId:i+1,reason:'accept'}))}]){
   fixture(invalid);await assert.rejects(api.storeOrderAttention(session,7),rejected(503));
  }
  fixture({storeId:7,asOf:attention.asOf,more:false,items:[]});
  assert.deepEqual((await api.storeOrderAttention(session,7)).items,[]);
 }finally{global.fetch=originalFetch}
});

test('platform category trees validate hierarchy and preserve configured order',async()=>{
 const api=client('browser');
 const {productCategoryTree,categoryIsWithin}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
 const root={id:2,nameAr:'غذاء',nameEn:'Food',aliases:[],parentId:null,sortOrder:20,icon:'coffee'};
 const child={...root,id:3,nameAr:'خبز',parentId:2,sortOrder:1,icon:'tag'};
 const first={...root,id:4,nameAr:'منزل',sortOrder:10,icon:'home'};
 try{
  fixture([root,child,first]);
  const rows=await api.publicProductCategories();
  assert.deepEqual(productCategoryTree(rows).map(x=>[x.category.id,x.depth,x.path]),
   [[4,0,'منزل'],[2,0,'غذاء'],[3,1,'غذاء / خبز']]);
  assert.equal(categoryIsWithin(3,2,rows),true);
  assert.equal(categoryIsWithin(2,3,rows),false);
  fixture([root,{...child,parentId:99}]);
  await assert.rejects(api.publicProductCategories(),rejected(503));
  fixture([{...root,parentId:3},child]);
  await assert.rejects(api.publicProductCategories(),rejected(503));
  fixture([{...root,parentId:3},child]);
  assert.equal(categoryIsWithin(2,99,[{...root,parentId:3},child]),false);
 }finally{global.fetch=originalFetch}
});

test('platform Store categories and product requests enforce ownership and decision evidence',async()=>{
 const api=client('browser'),rid='12345678-abcd-4000-8000-123456789abc';
 const storeCategory={id:2,nameAr:'مطاعم',destination:'stores',icon:'coffee',sortOrder:10,active:true,revision:'1'};
 const request={id:11,storeId:7,requestId:rid,nameAr:'خبز خاص',parentId:null,
  categoryId:null,state:'pending',note:'',revision:'1'};
 try{
  fixture([storeCategory]);assert.deepEqual(await api.publicDiscoveryCategories(),[storeCategory]);
  fixture([{...storeCategory,active:false}]);await assert.rejects(api.publicDiscoveryCategories(),rejected(503));
  fixture([storeCategory,{...storeCategory,id:1}]);await assert.rejects(api.operatorDiscoveryCategories(browser),rejected(503));
  fixture(request);
  assert.deepEqual(await api.submitStoreProductCategoryRequest(browser,7,{requestId:rid,nameAr:'خبز خاص',parentId:null}),request);
  fixture({...request,storeId:8});
  await assert.rejects(api.submitStoreProductCategoryRequest(browser,7,{requestId:rid,nameAr:'خبز خاص',parentId:null}),rejected(503));
  fixture([{...request,storeId:8}]);await assert.rejects(api.storeProductCategoryRequests(browser,7),rejected(503));
  fixture({...request,state:'approved',categoryId:4,revision:'2'});
  assert.equal((await api.resolveOperatorProductCategoryRequest(browser,11,
   {revision:'1',decision:'approve',categoryId:4,note:''})).categoryId,4);
  const calls=fixture({});
  await assert.rejects(api.resolveOperatorProductCategoryRequest(browser,11,
   {revision:'1',decision:'reject',categoryId:null,note:''}),rejected(400));
  assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch}
});

test('discovery categories accept semantic icons and confirm complete ordered readback',async()=>{
 const api=client('browser');
 const first={id:2,nameAr:'المطاعم',destination:'stores',icon:'restaurant',sortOrder:0,active:true,revision:'2'};
 const second={id:3,nameAr:'الصيدليات',destination:'stores',icon:'pharmacy',sortOrder:100,active:false,revision:'2'};
 const order=[{id:2,revision:'1'},{id:3,revision:'1'}];
 try{
  let calls=fixture([first,second]);
  assert.deepEqual(await api.orderOperatorDiscoveryCategories(browser,order),[first,second]);
  assert.equal(new URL(calls[0].url).pathname,'/operator/discovery-categories/order');
  assert.equal(calls[0].method,'PUT');
  fixture([first,{...second,sortOrder:200}]);
  await assert.rejects(api.orderOperatorDiscoveryCategories(browser,order),rejected(503));
  fixture([first,{...second,icon:'unknown'}]);
  await assert.rejects(api.orderOperatorDiscoveryCategories(browser,order),rejected(503));
  calls=fixture([]);
  await assert.rejects(api.orderOperatorDiscoveryCategories(browser,[order[0],order[0]]),rejected(400));
  assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch}
});

test('category icon library validates uploads, results and image URLs',async()=>{
 const api=client('browser'),digest='a'.repeat(64);
 const asset={digest,label:'أيقونة',rightsReference:'مرجع'};
 const input={base64:'YWJj',label:asset.label,rightsReference:asset.rightsReference,rightsConfirmed:true};
 try{
  const calls=fixture(asset);
  for(const body of [{...input,rightsConfirmed:false},{...input,base64:'bad'},
   {...input,label:' '},{...input,base64:'A'.repeat(699056)}]){
   await assert.rejects(api.uploadOperatorCategoryIcon(browser,body),rejected(400));
  }
  assert.equal(calls.length,0);
  assert.deepEqual(await api.uploadOperatorCategoryIcon(browser,input),asset);
  assert.equal(new URL(calls[0].url).pathname,'/operator/category-icons');
  assert.equal(api.categoryIconImageUri(digest),'http://127.0.0.1:1/category-icons/'+digest+'/image');
  assert.equal(api.operatorCategoryIconImageUri(digest),'http://127.0.0.1:1/operator/category-icons/'+digest+'/image');
  assert.throws(()=>api.categoryIconImageUri('../bad'),rejected(400));
  assert.throws(()=>api.categoryIconImageUri(digest+'\n'),rejected(400));
  fixture([asset,asset]);
  await assert.rejects(api.operatorCategoryIcons(browser),rejected(503));
  fixture([asset]);assert.deepEqual(await api.operatorCategoryIcons(browser),[asset]);
  fixture({...asset,rightsReference:'مرجع مختلف'});
  await assert.rejects(api.uploadOperatorCategoryIcon(browser,input),rejected(503));
 }finally{global.fetch=originalFetch}
});

test('Store media validates publication authority, private previews and public metadata', async () => {
 const api=client('browser'),digest='a'.repeat(64);
 const asset={digest,alt:'شعار',rightsReference:'مرجع',preview:'YWJj'};
 const state={revision:'1',state:'draft',publishedRevision:null,history:[],draft:{logo:asset,cover:null}};
 try {
  let calls=fixture(state);
  assert.deepEqual(await api.storeMedia(browser,7),state);
  assert.equal(new URL(calls[0].url).pathname,'/stores/7/media');
  calls=fixture(state);
  for(const command of ['publish','return','restore'])
   await assert.rejects(api.changeStoreMedia(browser,7,{revision:'0',command}),rejected(400));
  await assert.rejects(api.changeStoreMedia(browser,7,{revision:'0',command:'submit'},true),rejected(400));
  await assert.rejects(api.changeStoreMedia(browser,7,{revision:'0',command:'upload',kind:'logo',
   base64:'YWJj',alt:'شعار',rightsReference:'مرجع',rightsConfirmed:false}),rejected(400));
  assert.equal(calls.length,0);
  fixture({...state,revision:'3'});
  await assert.rejects(api.changeStoreMedia(browser,7,{revision:'1',command:'submit'}),rejected(503));
  const publicAsset={digest,alt:'شعار'};
  fixture([{storeId:7,logo:publicAsset,cover:null}]);
  assert.equal((await api.publicStoreMedia([7]))[0].logo.digest,digest);
  fixture([{storeId:7,logo:asset,cover:null}]);
  await assert.rejects(api.publicStoreMedia([7]),rejected(503));
  fixture([{storeId:8,logo:publicAsset,cover:null}]);
  await assert.rejects(api.publicStoreMedia([7]),rejected(503));
  calls=fixture([]);
  await assert.rejects(api.publicStoreMedia([7,7]),rejected(400));
  assert.equal(calls.length,0);
  assert.equal(api.storeMediaImageUri(7,'logo',digest),'http://127.0.0.1:1/store-media/7/logo/'+digest);
  assert.throws(()=>api.storeMediaImageUri(7,'logo','../invalid'),rejected(400));
 } finally {global.fetch=originalFetch}
});

test('Offer favorites reject mismatched private readback and popularity results', async () => {
 const api=client('browser'),row={itemId:9,storeId:7,title:'خبز'};
 try {
  let calls=fixture({items:[row],more:false});
  assert.deepEqual([...await api.favoriteOfferPageStatus(browser,[9])],[9]);
  assert.equal(new URL(calls[0].url).searchParams.get('offerIds'),'9');
  fixture({items:[{...row,storeId:8}],more:false});
  await assert.rejects(api.favoriteOffers(browser,undefined,7),rejected(503));
  fixture({items:[{...row,itemId:10}],more:false});
  await assert.rejects(api.favoriteOfferPageStatus(browser,[9]),rejected(503));
  fixture({itemId:9,saved:false});
  await assert.rejects(api.setFavoriteOffer(browser,9,true),rejected(503));
  calls=fixture([]);
  assert.deepEqual(await api.popularStoreOffers(7),[]);
  assert.equal(new URL(calls[0].url).pathname,'/public/stores/7/popular-offers');
  fixture([9,9]);
  await assert.rejects(api.popularStoreOffers(7),rejected(503));
  calls=fixture([]);
  assert.throws(()=>api.favoriteOfferPageStatus(browser,[9,9]),rejected(400));
  assert.equal(calls.length,0);
 } finally {global.fetch=originalFetch}
});

test('Customer order handover filters reject mismatched results and invalid inputs',async()=>{
 const api=client('browser');
 const pickup={id:8,storeId:7,revision:'1',status:'pending',paymentStatus:'unpaid',
  currency:'YER',totalMinor:250,handoverMethod:'pickup',
  items:[{itemId:1,title:'خبز',unit:'قطعة',unitPriceMinor:250,quantity:1,lineTotalMinor:250}]};
 try{
  global.fetch=async()=>Response.json([],{headers:{'X-Merchant-Context':'a'.repeat(64)}});
  await api.list(browser);
  let calls=fixture({items:[pickup],more:false});
  assert.deepEqual((await api.customerOrderPage(browser,'all',undefined,'خبز','pickup')).items,[pickup]);
  assert.equal(new URL(calls[0].url).searchParams.get('handover'),'pickup');
  await assert.rejects(api.customerOrderPage(browser,'all',undefined,undefined,'delivery'),rejected(503));
  calls=fixture({items:[],more:false});
  await assert.rejects(api.customerOrderPage(browser,'all',undefined,undefined,'other'),rejected(400));
  assert.equal(calls.length,0);
 }finally{global.fetch=originalFetch}
});
