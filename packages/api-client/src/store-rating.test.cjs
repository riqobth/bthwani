const test=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {validStoreRatingBreakdown}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/validation/store-rating.js'));
test('rating distribution must match the anonymous count and weighted total',()=>{
 const valid={storeId:9,count:3,total:10,counts:[1,0,0,1,1]};
 assert.equal(validStoreRatingBreakdown(valid,9),true);
 assert.equal(validStoreRatingBreakdown({storeId:9,count:0,total:0,counts:[0,0,0,0,0]},9),true);
 for(const bad of [{counts:undefined},{counts:[1,0,0,2]},{counts:[2,-1,0,1,1]},
  {count:4},{total:11},{storeId:8},{customerId:1},{counts:[1,0,0,1,1.5]}]){
  assert.equal(validStoreRatingBreakdown({...valid,...bad},9),false);
 }
});
