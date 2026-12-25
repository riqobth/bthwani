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
  await assert.rejects(api.createShoppingRequest(session,{requestId:key,productUrl:row.productUrl,quantity:2,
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
  await assert.rejects(api.createShoppingRequest(session,{requestId:key,productUrl:row.productUrl,quantity:1,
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
