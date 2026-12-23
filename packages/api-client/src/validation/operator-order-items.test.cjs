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

test('typed pack measurements are optional and strictly validated',()=>{
 const line={itemId:3,title:'أرز',unit:'عبوة 250 غ',unitPriceMinor:300,quantity:2,lineTotalMinor:600};
 const wrap=packMeasurement=>({orderId:7,items:[{...line,packMeasurement}]});
 assert.deepEqual(parse(wrap({kind:'mass',baseAmount:250}),7).items[0].packMeasurement,{kind:'mass',baseAmount:250});
 for(const packMeasurement of [null,{}, {kind:'mass',baseAmount:0},{kind:['mass'],baseAmount:250},{kind:'mass',baseAmount:1.5},{kind:'mass',baseAmount:250,extra:1}]){
  assert.throws(()=>parse(wrap(packMeasurement),7));
 }
});
