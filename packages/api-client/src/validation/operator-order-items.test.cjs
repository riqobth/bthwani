const test=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {parseOperatorOrderItems:parse}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/validation/operator-order-items.js'));
const item={itemId:1,title:'ماء',unit:'حبة',unitPriceMinor:0,quantity:2,lineTotalMinor:0};
test('Operator item snapshots stay exact, bounded and private',()=>{
 const valid={orderId:42,items:[item,{...item,itemId:2}]};
 assert.deepEqual(parse(valid,42),valid);
 for(const bad of [null,{}, {...valid,orderId:43},{...valid,customer:'private'},
  {...valid,items:[]},{...valid,items:Array(51).fill(item)},
  {...valid,items:[item,item]},{...valid,items:[{...item,address:'private'}]},
  {...valid,items:[{...item,quantity:0}]},{...valid,items:[{...item,unitPriceMinor:-1}]}]){
  assert.throws(()=>parse(bad,42));
 }
 assert.throws(()=>parse(valid,0));
});
