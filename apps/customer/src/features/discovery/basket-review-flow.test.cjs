const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {recordReviewOutcome}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/discovery/basket-review-flow.js'));

test('only a confirmed receipt for the selected Store in the active account becomes a review outcome',()=>{
 const flow={owner:'one',selectedStore:7,outcomes:[]};
 assert.equal(recordReviewOutcome(undefined,'one',7,12),undefined);
 assert.equal(recordReviewOutcome(flow,'other',7,12),flow);
 assert.equal(recordReviewOutcome(flow,'one',8,12),flow);
 assert.equal(recordReviewOutcome(flow,'one',7,0),flow);
 assert.equal(recordReviewOutcome(flow,'one',7,Number.MAX_SAFE_INTEGER+1),flow);
 const next=recordReviewOutcome(flow,'one',7,12);
 assert.deepEqual(next.outcomes,[{storeId:7,orderId:12}]);
 assert.equal(recordReviewOutcome(next,'one',7,12),next);
 const another=recordReviewOutcome({...next,selectedStore:8},'one',8,13);
 assert.deepEqual(another.outcomes,[{storeId:7,orderId:12},{storeId:8,orderId:13}]);
 assert.deepEqual(flow.outcomes,[]);
});
