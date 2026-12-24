const test=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {matchesReturnInspection}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/orders/return-recovery.js'));
test('lost return responses recover only the same complete measured receipt and inspection',()=>{
 const order={id:7,items:[{itemId:8,quantity:1,measuredQuantity:{kind:'mass',requestedBase:400}}],
  returnedItems:[{orderId:7,itemId:8,quantity:1,condition:null}]};
 const measurement={kind:'mass',receivedBase:400};
 assert.equal(matchesReturnInspection(order,8,{action:'receive',measurement}),true);
 assert.equal(matchesReturnInspection(order,8,{action:'receive',measurement:{...measurement,receivedBase:399}}),false);
 assert.equal(matchesReturnInspection(order,8,{action:'receive',measurement:{...measurement,kind:'volume'}}),false);
 assert.equal(matchesReturnInspection(order,8,{action:'receive',quantity:1}),false);
 assert.equal(matchesReturnInspection(order,8,{action:'inspect',condition:'damaged',measurement}),false);
 const inspected={...order,returnedItems:[{...order.returnedItems[0],condition:'damaged'}]};
 assert.equal(matchesReturnInspection(inspected,8,{action:'inspect',condition:'damaged',measurement}),true);
 assert.equal(matchesReturnInspection(inspected,9,{action:'inspect',condition:'damaged',measurement}),false);
 const discrete={id:7,items:[{itemId:8,quantity:2}],returnedItems:[{orderId:7,itemId:8,quantity:2,condition:null}]};
 assert.equal(matchesReturnInspection(discrete,8,{action:'receive',quantity:2}),true);
 assert.equal(matchesReturnInspection(discrete,8,{action:'receive',quantity:1}),false);
});
