const test=require('node:test');
const assert=require('node:assert/strict');
const {validOperatorOrderItemsScope:valid}=require('./operator-order-items-scope.ts');
test('only exact bounded order envelopes are accepted',()=>{
 assert.ok(valid({orderId:42,items:[{}]},42));
 assert.ok(valid({orderId:42,items:Array(50).fill({})},42));
 for(const v of [null,[],{}, {orderId:43,items:[{}]}, {orderId:42,items:[]},
  {orderId:42,items:Array(51).fill({})},{orderId:42,items:[{}],address:'private'},
  {orderId:42,items:'invalid'}])assert.equal(valid(v,42),false);
 for(const id of [0,-1,NaN,Number.MAX_SAFE_INTEGER+1])assert.equal(valid({orderId:id,items:[{}]},id),false);
});
