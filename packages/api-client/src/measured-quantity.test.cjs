const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const root=process.env.BTHWANI_CLIENT_TEST_OUTPUT;
const {measurementUnit,validOfferRevision,validBaseAmount,parseMeasuredQuantity,parseVariableOffer,reviewedMeasurement}=
 require(path.join(root,'packages/api-client/src/measured-quantity.js'));
const offer={storeId:1,itemId:2,title:'Rice',kind:'mass',baseUnit:'غ',basisBase:1000,rateMinor:1250,
 currency:'YER',revision:'9223372036854775807',availableBase:1500,centralAvailableBase:1500,
 pickupStock:[{branchId:'12345678-1234-1234-1234-123456789abc',availableBase:500}]};
test('exact measured review preserves the price and rejects fractional minor units and insufficient stock',()=>{
 assert.equal(measurementUnit('volume'),'مل');assert.equal(measurementUnit('length'),'مم');
 assert.deepEqual(reviewedMeasurement(offer,400),{kind:'mass',baseUnit:'غ',requestedBase:400,basisBase:1000,
  rateMinor:1250,currency:'YER',offerRevision:offer.revision,amountMinor:500});
 for(const qty of [0,-1,0.5,1,2001,2147483648])assert.equal(reviewedMeasurement(offer,qty),null);
 assert.equal(reviewedMeasurement({...offer,rateMinor:0},1).amountMinor,0);
 assert.equal(reviewedMeasurement({...offer,rateMinor:Number.MAX_SAFE_INTEGER},2000),null);
 assert.equal(reviewedMeasurement(offer,400,offer.pickupStock[0].branchId).amountMinor,500);
 assert.equal(reviewedMeasurement(offer,600,offer.pickupStock[0].branchId),null);
});
test('reject malformed projections, conflicting terms and duplicate branch identities',()=>{
 assert.deepEqual(parseVariableOffer(offer,1),offer);
 const own={...offer,stockId:'12345678-1234-1234-1234-123456789abd',available:true};
 assert.deepEqual(parseVariableOffer(own,1,true),own);
 for(const changed of [{...offer,storeId:9},{...offer,baseUnit:'مل'},{...offer,basisBase:10},
  {...offer,revision:'9223372036854775808'},{...offer,rateMinor:-1},{...offer,extra:1},
  {...offer,availableBase:2000},{...offer,pickupStock:[...offer.pickupStock,...offer.pickupStock]}])assert.throws(()=>parseVariableOffer(changed,1));
 const measured=reviewedMeasurement(offer,400);
 assert.deepEqual(parseMeasuredQuantity(measured),measured);
 const serverOrder=Object.fromEntries(Object.entries(measured).reverse());
 assert.equal(JSON.stringify(parseMeasuredQuantity(serverOrder)),JSON.stringify(parseMeasuredQuantity(measured)));
 for(const changed of [{...measured,amountMinor:501},{...measured,requestedBase:1},{...measured,baseUnit:'مل'},
  {...measured,offerRevision:'01'},{...measured,extra:1}])assert.throws(()=>parseMeasuredQuantity(changed));
 assert.equal(validOfferRevision('1'),true);assert.equal(validOfferRevision('0'),false);
 assert.equal(validBaseAmount(2147483647),true);assert.equal(validBaseAmount(2147483648),false);
});
test('saved measured checkout accepts the same snapshot in server field order',async()=>{
 const {productClient}=require(path.join(root,'packages/api-client/src/index.js'));
 const originalFetch=global.fetch;
 const session={mode:'browser'},api=productClient('http://127.0.0.1:1','http://127.0.0.1:1','browser');
 const measured=reviewedMeasurement(offer,400);
 const body={requestId:'12345678-1234-4234-8234-123456789abc',storeId:1,handoverMethod:'pickup',
  centralPickup:{name:'Store',city:'Aden',address:'Street'},
  items:[{itemId:2,quantity:1,expected:{title:'Rice',unit:'400 غ',priceMinor:500,currency:'YER'},measuredQuantity:measured}]};
 global.fetch=async request=>{
  if(new URL(request.url).pathname==='/stores')return Response.json([],{headers:{'X-Merchant-Context':'a'.repeat(64)}});
  assert.equal(new URL(request.url).pathname,'/orders/checkout-attempt');
  const sent=await request.json();
  sent.items[0].measuredQuantity=Object.fromEntries(Object.entries(sent.items[0].measuredQuantity).reverse());
  return Response.json(sent);
 };
 try{await api.list(session);assert.deepEqual(await api.saveCheckoutAttempt(session,body),body)}
 finally{global.fetch=originalFetch}
});
test('measured checkout binds exactly one reviewed pickup destination',()=>{
 const {parseReviewedCheckout,parseOrder,reviewedOrder}=require(path.join(root,'packages/api-client/src/validation/commerce.js'));
 const measured=reviewedMeasurement(offer,400);
 const centralPickup={name:'Store',city:'Aden',address:'Street'};
 const body={requestId:'12345678-1234-4234-8234-123456789abc',storeId:1,handoverMethod:'pickup',centralPickup,
  items:[{itemId:2,quantity:1,expected:{title:'Rice',unit:'400 غ',priceMinor:500,currency:'YER'},measuredQuantity:measured}]};
 assert.deepEqual(parseReviewedCheckout(body,400),body);
 const {centralPickup:_,...missing}=body;
 for(const bad of [missing,{...body,centralPickup:{...centralPickup,address:''}},
  {...body,centralPickup:{...centralPickup,extra:true}},
  {...body,pickupSelection:{branchId:'12345678-1234-4234-8234-123456789abc',revision:'1'}},
  {...body,items:[{...body.items[0],measuredQuantity:undefined}]}])assert.throws(()=>parseReviewedCheckout(bad,400));
 const order={id:3,storeId:1,status:'pending',currency:'YER',totalMinor:500,revision:'1',paymentStatus:'unpaid',
  handoverMethod:'pickup',centralPickup,items:[{itemId:2,title:'Rice',unit:'400 غ',unitPriceMinor:500,
   quantity:1,lineTotalMinor:500,measuredQuantity:measured}]};
 assert.deepEqual(parseOrder(order).centralPickup,centralPickup);
 assert.deepEqual(reviewedOrder(order,body).centralPickup,centralPickup);
 assert.throws(()=>reviewedOrder({...order,centralPickup:{...centralPickup,address:'Other'}},body));
 const {centralPickup:__,...withoutPickup}=order;
 assert.throws(()=>parseOrder(withoutPickup));
});
