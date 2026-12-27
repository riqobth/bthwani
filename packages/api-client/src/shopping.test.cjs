const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {productClient,ServiceError}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
const session={mode:'native',token:'synthetic-session'};
const key='b0000000-0000-4000-8000-000000000001';
const quote={revision:1,currency:'USD',productMinor:5000,internationalShipMinor:200,dutiesFeesMinor:0,
 localDeliveryMinor:100,expiresAt:'2090-01-01T00:00:00Z',estimatedDeliveryAt:'2090-01-05T00:00:00Z'};
const row={id:7,productUrl:'https://example.com/item',optionsText:'blue',quantity:2,state:'quoted',
 quote,acceptedQuoteRevision:null,revision:2,createdAt:'2026-12-25T00:00:00Z',updatedAt:'2026-12-25T00:00:00Z',
 destination:{serviceAreaId:1,serviceAreaName:'Area',cityId:2,cityName:'City',address:'Street',recipientName:'Name'}};
const failure=status=>e=>e instanceof ServiceError&&e.status===status;
function client(){return productClient('http://127.0.0.1:1','http://127.0.0.1:1','native')}
test('shopping quote readback validates amounts, ownership route and cursor',async()=>{
 const api=client(),original=global.fetch,calls=[];
 try{
  global.fetch=async req=>{calls.push(req);return Response.json({items:[row]})};
  assert.deepEqual(await api.customerShoppingRequests(session,8),[row]);
  assert.equal(new URL(calls[0].url).searchParams.get('before'),'8');
  global.fetch=async()=>Response.json({items:[{...row,quote:{...quote,productMinor:Number.MAX_SAFE_INTEGER}}]});
  await assert.rejects(api.customerShoppingRequests(session),failure(503));
  global.fetch=async()=>Response.json({...row,quote:null});
  await assert.rejects(api.customerShoppingRequestByKey(session,key),failure(503));
  await assert.rejects(api.customerShoppingRequestByKey(session,'bad'),failure(400));
 }finally{global.fetch=original}
});
test('shopping writes reject mismatched receipts and preserve conflicts',async()=>{
 const api=client(),original=global.fetch;
 try{
  global.fetch=async()=>Response.json({id:7,state:'accepted',revision:3});
  assert.deepEqual(await api.acceptShoppingQuote(session,7,{revision:2,quoteRevision:1}),{id:7,state:'accepted',revision:3});
  global.fetch=async()=>Response.json({id:8,state:'accepted',revision:3});
  await assert.rejects(api.acceptShoppingQuote(session,7,{revision:2,quoteRevision:1}),failure(503));
  global.fetch=async()=>Response.json({}, {status:409});
  await assert.rejects(api.createShoppingRequest(session,{requestId:key,productUrl:row.productUrl,quantity:2,siteId:1,
   destination:{kind:'saved',addressId:1,addressRevision:'1'}}),failure(409));
 }finally{global.fetch=original}
});
test('purchase intent and reconciliation require matching scoped evidence',async()=>{
 const api=client(),original=global.fetch;
 const commandId='c0000000-0000-4000-8000-000000000011';
 try{
  global.fetch=async()=>Response.json({id:7,state:'purchasing',revision:4});
  assert.equal((await api.beginShoppingPurchase(session,7,{revision:3,commandId})).state,'purchasing');
  global.fetch=async()=>Response.json({commandId,status:'unknown',externalRef:null,diagnosticCode:'timeout'});
  assert.equal((await api.operatorShoppingPurchase(session,7)).status,'unknown');
  global.fetch=async()=>Response.json({commandId,status:'confirmed',externalRef:null,diagnosticCode:null});
  await assert.rejects(api.operatorShoppingPurchase(session,7),failure(503));
  await assert.rejects(api.recordShoppingPurchaseOutcome(session,7,{revision:4,commandId,outcome:'confirmed'}),failure(400));
  await assert.rejects(api.recordShoppingPurchaseOutcome(session,7,{revision:4,commandId,outcome:'unknown',externalRef:'PO',diagnosticCode:'timeout'}),failure(400));
  global.fetch=async()=>Response.json({id:7,state:'purchase_unknown',revision:5});
  assert.equal((await api.recordShoppingPurchaseOutcome(session,7,{revision:4,commandId,outcome:'unknown',diagnosticCode:'timeout'})).revision,5);
 }finally{global.fetch=original}
});
test('shopping destinations keep private details out of the operator projection',async()=>{
 const api=client(),original=global.fetch;
 try{
  global.fetch=async()=>Response.json({items:[row]});
  await assert.rejects(api.operatorShoppingRequests(session),failure(503));
  const {address,recipientName,...area}=row.destination;
  global.fetch=async()=>Response.json({items:[{...row,destination:area}]});
  assert.equal((await api.operatorShoppingRequests(session))[0].destination.serviceAreaId,1);
  await assert.rejects(api.customerShoppingRequests(session),failure(503));
  await assert.rejects(api.createShoppingRequest(session,{requestId:key,productUrl:row.productUrl,quantity:1,siteId:1,
   destination:{kind:'manual',serviceAreaId:1,address:'Street',recipientName:'Name',latitude:0}}),failure(400));
  global.fetch=async()=>Response.json({id:7,state:'draft',revision:3});
  assert.equal((await api.attachShoppingDestination(session,7,{revision:2,
   destination:{kind:'saved',addressId:1,addressRevision:'1'}})).revision,3);
 }finally{global.fetch=original}
});
test('hub receipt validates scoped readback and replays the original revision',async()=>{
 const api=client(),original=global.fetch;
 const hub={id:7,productUrl:row.productUrl,optionsText:'blue',quantity:2,state:'purchased',revision:6,purchaseRef:'PO-7',purchaseVerified:true};
 try{
  global.fetch=async()=>Response.json({items:[hub]});
  assert.deepEqual(await api.operatorShoppingHubRequests(session),[hub]);
  global.fetch=async()=>Response.json({items:[{...hub,recipientName:'Private'}]});
  await assert.rejects(api.operatorShoppingHubRequests(session),failure(503));
  global.fetch=async()=>Response.json({items:[{...hub,state:'received_hub'}]});
  await assert.rejects(api.operatorShoppingHubRequests(session),failure(503));
  global.fetch=async()=>Response.json({items:[{...hub,state:'received_hub',revision:7,
   receipt:{conditionNote:'sealed',receivedAt:'2026-12-25T00:00:00Z',fromRevision:6}}]});
  assert.equal((await api.operatorShoppingHubRequests(session))[0].receipt.fromRevision,6);
  await assert.rejects(api.recordShoppingHubReceipt(session,7,{revision:6,conditionNote:'a\nb'}),failure(400));
  global.fetch=async()=>Response.json({id:7,state:'received_hub',revision:7});
  assert.equal((await api.recordShoppingHubReceipt(session,7,{revision:6,conditionNote:'sealed'})).revision,7);
 }finally{global.fetch=original}
});
test('historical custody stays readable without inventing a quote',async()=>{
 const api=client(),original=global.fetch;
 try{
  const historical=['group_assignment_unverified','delivery_unverified','legacy_delivery_confirmed','legacy_hub_unverified']
   .map((state,index)=>({...row,id:4-index,state,quote:null,acceptedQuoteRevision:null}));
  global.fetch=async()=>Response.json({items:historical});
  assert.deepEqual(await api.customerShoppingRequests(session),historical);
  global.fetch=async()=>Response.json({items:[{...historical[0],state:'delivered'}]});
  await assert.rejects(api.customerShoppingRequests(session),failure(503));
 }finally{global.fetch=original}
});
test('shopping groups reject private fields and inconsistent item membership',async()=>{
 const api=client(),original=global.fetch;
 const item={requestId:7,revision:2,requestRevision:6,state:'at_hub'};
 const group={id:4,captainPersonId:3,vehicleId:8,selectionRevision:1,identityRevision:2,
  state:'accepted',revision:2,items:[item]};
 try{
  global.fetch=async()=>Response.json({items:[group],next:null});
  assert.deepEqual((await api.operatorShoppingGroups(session)).items,[group]);
  for(const invalid of [{...group,address:'Private'},{...group,items:[{...item,proof:'1234ABCD'}]},
   {...group,items:[item,item]},{...group,items:[]},{...group,vehicleId:0}]){
   global.fetch=async()=>Response.json({items:[invalid],next:null});
   await assert.rejects(api.operatorShoppingGroups(session),failure(503));
  }
  await assert.rejects(api.createShoppingGroup(session,{commandId:key,captainPersonId:3,vehicleId:8,
   selectionRevision:1,identityRevision:2,requests:[{id:7,revision:6},{id:7,revision:6}]}),failure(400));
 }finally{global.fetch=original}
});
test('finance keeps delivered and returned evidence distinct',async()=>{
 const api=client(),original=global.fetch;
 const delivered={evidenceId:10,requestId:7,groupId:4,itemRevision:5,outcome:'delivered',occurredAt:'2026-12-25T00:00:00Z',
  quoteRevision:1,currency:'USD',productMinor:100,internationalShipMinor:20,dutiesFeesMinor:0,
  localDeliveryMinor:5,purchaseAttemptId:3,hubReceiptId:2,settlementState:'policy_required'};
 const returned={...delivered,evidenceId:9,requestId:6,outcome:'returned',settlementState:'not_delivered'};
 try{
  global.fetch=async()=>Response.json({items:[delivered,returned],next:null});
  assert.deepEqual((await api.operatorShoppingFinanceEvidence(session)).items,[delivered,returned]);
  for(const bad of [{...delivered,settlementState:'not_delivered'},{...returned,settlementState:'policy_required'},
   {...delivered,productMinor:Number.MAX_SAFE_INTEGER},{...delivered,address:'private'}]){
   global.fetch=async()=>Response.json({items:[bad],next:null});
   await assert.rejects(api.operatorShoppingFinanceEvidence(session),failure(503));
  }
  await assert.rejects(api.operatorShoppingFinanceEvidence(session,0),failure(400));
 }finally{global.fetch=original}
});

test('policy attention requests only actionable evidence and rejects a returned row',async()=>{
 const api=client(),original=global.fetch,calls=[];
 const delivered={evidenceId:10,requestId:7,groupId:4,itemRevision:5,outcome:'delivered',occurredAt:'2026-12-25T00:00:00Z',
  quoteRevision:1,currency:'USD',productMinor:100,internationalShipMinor:20,dutiesFeesMinor:0,
  localDeliveryMinor:5,purchaseAttemptId:3,hubReceiptId:2,settlementState:'policy_required'};
 const returned={...delivered,evidenceId:9,requestId:6,outcome:'returned',settlementState:'not_delivered'};
 try{
  global.fetch=async req=>{calls.push(req);return Response.json({items:[delivered],next:null})};
  assert.deepEqual((await api.operatorShoppingFinanceEvidence(session,undefined,'policy_required')).items,[delivered]);
  assert.equal(new URL(calls[0].url).searchParams.get('state'),'policy_required');
  global.fetch=async()=>Response.json({items:[returned],next:null});
  await assert.rejects(api.operatorShoppingFinanceEvidence(session,undefined,'policy_required'),failure(503));
  await assert.rejects(api.operatorShoppingFinanceEvidence(session,undefined,'returned'),failure(400));
 }finally{global.fetch=original}
});
