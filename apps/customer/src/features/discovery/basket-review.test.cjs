const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {basketPage,inspectBasket}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/discovery/basket-review.js'));
const expected={title:'Pack',unit:'piece',priceMinor:150,currency:'YER'};
const line={itemId:1,raw:'٣',expected};
const store={id:7,acceptingOrders:true,pickupEnabled:true,deliveryEnabled:false,serviceAreas:[],scheduleEnabled:false,openNow:true};
const offer={id:1,storeId:7,...expected,stockQty:5};
test('basket review pages make at most three independent nonempty Store reads',()=>{
 const carts={1:{},2:{1:line},3:{1:line},4:{1:line},5:{1:line},6:{1:line}};
 assert.deepEqual(basketPage(carts,0).entries.map(([id])=>id),['2','3','4']);
 assert.deepEqual(basketPage(carts,20).entries.map(([id])=>id),['5','6']);
 assert.deepEqual(basketPage({},-1),{page:0,pages:1,count:0,entries:[]});
});
test('keeps a subtotal in its own currency; changed, missing and insufficient offers are not quoted',()=>{
 const cart={1:line};
 assert.deepEqual(inspectBasket(store,[offer],cart),{kind:'reviewed',total:450,currency:'YER'});
 for(const offers of [[],[{...offer,priceMinor:151}],[{...offer,stockQty:2}],[{...offer,currency:'USD'}]]){
  assert.deepEqual(inspectBasket(store,offers,cart),{kind:'changed'});
 }
});
test('does not present a Store as review-ready when shut or when free pickup is unavailable',()=>{
 assert.deepEqual(inspectBasket({...store,scheduleEnabled:true,openNow:false},[offer],{1:line}),{kind:'closed'});
 const free={...expected,priceMinor:0};
 const deliveryOnly={...store,pickupEnabled:false,deliveryEnabled:true,serviceAreas:[{serviceAreaId:2}]};
 assert.deepEqual(inspectBasket(deliveryOnly,[{...offer,...free}],{1:{...line,expected:free}}),{kind:'pickup-required'});
 assert.deepEqual(inspectBasket(store,[{...offer,...free}],{1:{...line,expected:free}}),{kind:'reviewed',total:0,currency:'YER'});
});
