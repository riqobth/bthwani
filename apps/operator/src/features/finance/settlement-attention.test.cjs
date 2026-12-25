const {test}=require('node:test');
const assert=require('node:assert/strict');
const {settlementAttention}=require('./settlement-attention.ts');
test('settlement attention prioritizes missing terms, filters and preserves source records',()=>{
 const rows=[{orderId:3,storeId:8,currency:'YER',commissionBps:0},
  {orderId:5,storeId:7,currency:'USD',commissionBps:null},
  {orderId:2,storeId:9,currency:'YER',commissionBps:null}];
 const original=structuredClone(rows);
 if(JSON.stringify(settlementAttention(rows,false).visible.map(r=>r.orderId))!==JSON.stringify([2,5,3]))
  throw new Error('Missing terms must precede other orders');
 assert.equal(settlementAttention(rows,false).missing,2);
 assert.deepEqual(settlementAttention(rows,true).visible.map(r=>r.orderId),[2,5]);
 assert.deepEqual(rows,original);
});
test('a referred settlement selects only the exact order, including when IDs share a prefix',()=>{
 const rows=[{orderId:9021,storeId:2,commissionBps:null},{orderId:902,storeId:1,commissionBps:null}];
 assert.deepEqual(settlementAttention(rows,false,902).visible.map(row=>row.orderId),[902]);
 assert.deepEqual(settlementAttention(rows,false,90).visible,[]);
 assert.deepEqual(settlementAttention(rows,false).visible.map(row=>row.orderId),[902,9021]);
});
