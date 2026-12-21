const {test}=require('node:test');
const assert=require('node:assert/strict');
const {validSupportOrderFilter,supportOrderMatches}=require('./support-order-scope.ts');
test('only Operators can request a positive safe order ID',()=>{
 assert.equal(validSupportOrderFilter(false,undefined),true);
 assert.equal(validSupportOrderFilter(true,8),true);
 assert.equal(validSupportOrderFilter(false,8),false);
 for(const id of [0,-1,1.5,NaN,Number.MAX_SAFE_INTEGER+1])assert.equal(validSupportOrderFilter(true,id),false);
});
test('every returned case belongs to the requested order',()=>{
 assert.equal(supportOrderMatches([{orderId:8},{orderId:8}],8),true);
 assert.equal(supportOrderMatches([{orderId:8},{orderId:9}],8),false);
 assert.equal(supportOrderMatches([],8),true);
 assert.equal(supportOrderMatches([{orderId:9}],undefined),true);
});
