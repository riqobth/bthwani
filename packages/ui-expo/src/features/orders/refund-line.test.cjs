const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {matchesRefundLine}=require(process.env.BTHWANI_CLIENT_TEST_OUTPUT?
 path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/ui-expo/src/features/orders/refund-line.js'):'./refund-line.ts');
test('readback matches the inspected line, currency and quantities',()=>{
 const item={itemId:4,quantity:3,lineTotalMinor:600};
 const receipt={orderId:6,itemId:4,currency:'YER',amountMinor:200,soldQuantity:3,returnedQuantity:1};
 const matches=row=>matchesRefundLine(row,6,'YER',item,1);
 assert.ok(matches(receipt));
 for(const changed of [{orderId:5},{itemId:3},{currency:'USD'},{amountMinor:601},{soldQuantity:2},{returnedQuantity:2}]){
  assert.equal(matches({...receipt,...changed}),false);
 }
 const full={orderId:6,itemId:4,currency:'YER',amountMinor:480};
 assert.ok(matchesRefundLine(full,6,'YER',item,3));
 assert.equal(matches(full),false);
});
