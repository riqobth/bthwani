const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {recordReviewOutcome,recordRecoveredReviewOutcome}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/checkout/basket-review-flow.js'));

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

test('a recovered sibling joins only its exact active owned journey',()=>{
 const flow={owner:'one',journeyId:'journey',outcomes:[{storeId:7,orderId:12}]};
 const journeys=[{journeyId:'journey',stores:[
  {requestId:'first',storeId:7,state:'recorded',orderId:12},
  {requestId:'second',storeId:8,state:'pending',orderId:null},
  {requestId:'closed',storeId:9,state:'closed',orderId:null}
 ]},{journeyId:'other',stores:[{requestId:'unrelated',storeId:8,state:'pending',orderId:null}]}];
 assert.equal(recordRecoveredReviewOutcome(flow,'two','second',8,13,journeys),flow);
 assert.equal(recordRecoveredReviewOutcome(flow,'one','unrelated',8,13,journeys),flow);
 assert.equal(recordRecoveredReviewOutcome(flow,'one','second',7,13,journeys),flow);
 assert.equal(recordRecoveredReviewOutcome(flow,'one','closed',9,14,journeys),flow);
 assert.equal(recordRecoveredReviewOutcome(flow,'one','first',7,99,journeys),flow);
 const next=recordRecoveredReviewOutcome(flow,'one','second',8,13,journeys);
 assert.deepEqual(next.outcomes,[{storeId:7,orderId:12},{storeId:8,orderId:13}]);
 assert.equal(recordRecoveredReviewOutcome(next,'one','second',8,13,journeys),next);
});
