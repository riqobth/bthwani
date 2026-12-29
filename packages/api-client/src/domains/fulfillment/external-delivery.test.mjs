import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,nextResolve){
 if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))
  return nextResolve(specifier+'.ts',context);
 return nextResolve(specifier,context);
}});
const {externalDeliveryOperations}=await import('./external-delivery.ts');

const reqId='00000000-0000-4000-8000-00000000c201';
const quoteInput={
 requestId:reqId,
 pickupStoreName:'مخبز التجربة',
 pickupCity:'صنعاء',
 pickupAddress:'شارع الزبيري - قرب جولة عصر',
 recipientName:'أحمد محمد',
 recipientPhone:'770001234',
 dropoffAddress:'حي حدة - شارع إيران',
 dropoffLat:15.322,
 dropoffLng:44.191,
 distanceMeters:2500,
 currency:'YER',
};
const quotedRecord={
 id:11,
 requestId:reqId,
 storeId:3,
 merchantPersonId:1,
 pickupStoreName:'مخبز التجربة',
 pickupCity:'صنعاء',
 pickupAddress:'شارع الزبيري - قرب جولة عصر',
 recipientName:'أحمد محمد',
 recipientPhone:'770001234',
 dropoffAddress:'حي حدة - شارع إيران',
 dropoffLat:15.322,
 dropoffLng:44.191,
 distanceMeters:2500,
 quotedFeeMinor:800,
 currency:'YER',
 state:'quoted',
 revision:1,
 consentConfirmed:false,
 consentConfirmedAt:null,
 cancelReason:null,
 createdAt:'2026-12-30T10:00:00Z',
 updatedAt:'2026-12-30T10:00:00Z',
};

function fixture(data,status=200){
 const calls=[];
 const request=async(...args)=>{calls.push(args);return {data,response:{ok:status===200,status}}};
 return {calls,ops:externalDeliveryOperations({api:{GET:request,POST:request},writeHeaders:()=>({}),bounded:f=>f(undefined)})};
}

test('quotes and reads external delivery',async()=>{
 const f=fixture(quotedRecord);
 assert.deepEqual(await f.ops.quoteExternalDelivery({},3,quoteInput),quotedRecord);
 assert.equal(f.calls[0][0],'/fulfillment/stores/{storeId}/external-deliveries/quote');

 const withoutOptional={
  requestId:reqId,
  pickupCity:'صنعاء',
  pickupAddress:'شارع الزبيري',
  recipientName:'أحمد محمد',
  recipientPhone:'770001234',
  dropoffAddress:'حي حدة',
  distanceMeters:0,
 };
 const nullCoordRecord={...quotedRecord,dropoffLat:null,dropoffLng:null,distanceMeters:0,quotedFeeMinor:500};
 assert.deepEqual(await fixture(nullCoordRecord).ops.quoteExternalDelivery({},3,withoutOptional),nullCoordRecord);

 const readFixture=fixture(quotedRecord);
 assert.deepEqual(await readFixture.ops.readExternalDelivery({},3,11),quotedRecord);
 assert.equal(readFixture.calls[0][0],'/fulfillment/stores/{storeId}/external-deliveries/{id}');
});

test('strictly rejects goodsValue fields and unknown fields on quote input',async()=>{
 for(const extra of [
  {goodsValueMinor:5000},
  {goodsValue:50},
  {goodsValueCurrency:'YER'},
  {orderValueMinor:1000},
  {unknownField:'x'},
 ]){
  await assert.rejects(
   fixture(quotedRecord).ops.quoteExternalDelivery({},3,{...quoteInput,...extra}),
   {status:400},
  );
 }
});

test('validates coordinates, distance, phone, and requestId on quote input',async()=>{
 for(const patch of [
  {requestId:'00000000-0000-0000-0000-000000000000'},
  {requestId:reqId.toUpperCase()},
  {dropoffLat:15.322,dropoffLng:null},
  {dropoffLat:null,dropoffLng:44.191},
  {dropoffLat:91,dropoffLng:44.191},
  {dropoffLat:15.322,dropoffLng:181},
  {distanceMeters:-1},
  {distanceMeters:200001},
  {distanceMeters:12.5},
  {recipientPhone:'12345'},
  {currency:'yer'},
  {pickupCity:''},
 ]){
  await assert.rejects(
   fixture(quotedRecord).ops.quoteExternalDelivery({},3,{...quoteInput,...patch}),
   {status:400},
  );
 }
});

test('rejects malformed responses including goodsValue fields',async()=>{
 for(const patch of [
  {goodsValueMinor:5000},
  {storeId:99},
  {id:12},
  {dropoffLat:15.322,dropoffLng:null},
  {state:'confirmed',consentConfirmed:false,consentConfirmedAt:null},
  {state:'confirmed',consentConfirmed:true,consentConfirmedAt:null},
  {state:'pending'},
  {currency:'sar'},
  {revision:0},
  {quotedFeeMinor:-1},
  {distanceMeters:200001},
 ]){
  await assert.rejects(
   fixture({...quotedRecord,...patch}).ops.readExternalDelivery({},3,11),
   {status:503},
  );
 }
 await assert.rejects(
  fixture({...quotedRecord,requestId:'22222222-2222-4222-8222-222222222222'}).ops.quoteExternalDelivery({},3,quoteInput),
  {status:503},
 );
});

test('validates confirm and cancel operations with consent and revision fencing',async()=>{
 const confirmed={
  ...quotedRecord,
  state:'confirmed',
  revision:2,
  consentConfirmed:true,
  consentConfirmedAt:'2026-12-30T10:05:00Z',
 };
 assert.deepEqual(
  await fixture(confirmed).ops.confirmExternalDelivery({},3,11,{expectedRevision:1,consentConfirmed:true}),
  confirmed,
 );
 await assert.rejects(
  fixture(confirmed).ops.confirmExternalDelivery({},3,11,{expectedRevision:1,consentConfirmed:false}),
  {status:400},
 );
 await assert.rejects(
  fixture(confirmed).ops.confirmExternalDelivery({},3,11,{expectedRevision:0,consentConfirmed:true}),
  {status:400},
 );
 await assert.rejects(
  fixture(confirmed).ops.confirmExternalDelivery({},3,11,{expectedRevision:1,consentConfirmed:true,goodsValueMinor:100}),
  {status:400},
 );
 await assert.rejects(
  fixture(quotedRecord).ops.confirmExternalDelivery({},3,11,{expectedRevision:1,consentConfirmed:true}),
  {status:503},
 );
 await assert.rejects(
  fixture({},409).ops.confirmExternalDelivery({},3,11,{expectedRevision:1,consentConfirmed:true}),
  {status:409},
 );

 const cancelled={
  ...confirmed,
  state:'cancelled',
  revision:3,
  cancelReason:'تراجع العميل عن الاستلام',
 };
 assert.deepEqual(
  await fixture(cancelled).ops.cancelExternalDelivery({},3,11,{expectedRevision:2,reason:'تراجع العميل عن الاستلام'}),
  cancelled,
 );
 assert.deepEqual(
  await fixture({...cancelled,cancelReason:null}).ops.cancelExternalDelivery({},3,11,{expectedRevision:2}),
  {...cancelled,cancelReason:null},
 );
 await assert.rejects(
  fixture(cancelled).ops.cancelExternalDelivery({},3,11,{expectedRevision:2,goodsValueMinor:100}),
  {status:400},
 );
 await assert.rejects(
  fixture(cancelled).ops.cancelExternalDelivery({},3,11,{expectedRevision:2,reason:'ا'.repeat(241)}),
  {status:400},
 );
 await assert.rejects(
  fixture({},409).ops.cancelExternalDelivery({},3,11,{expectedRevision:2,reason:'ملغي مسبقا'}),
  {status:409},
 );
});
