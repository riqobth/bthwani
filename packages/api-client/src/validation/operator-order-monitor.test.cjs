const {test}=require('node:test');
const assert=require('node:assert/strict');
const {validOperatorOrderMonitorFilters:filters,validOperatorOrderMonitorPage:page}=require('./operator-order-monitor.ts');
const row={id:4,storeId:2,storeName:'متجر',status:'ready',currency:'YER',totalMinor:0,revision:'1',createdAt:'2026-01-01T00:00:00Z',handoverMethod:'delivery',deliveryStage:'offered'};
test('monitor filters require valid identifiers and known states',()=>{
 assert.ok(filters({})); assert.ok(filters({before:1,status:'ready',stage:'all'}));
 for(const f of [{before:0},{orderId:-1},{storeId:1.5},{status:'unknown'},{stage:'unknown'}]) assert.ok(!filters(f));
});
test('monitor pages enforce scope, order, privacy and bounds',()=>{
 assert.ok(page({items:[row],more:false},{stage:'offered',storeId:2}));
 for(const f of [{before:4},{orderId:3},{storeId:1},{status:'pending'},{stage:'assigned'}])
  assert.ok(!page({items:[row],more:false},f));
 for(const p of [{items:[{...row,address:'private'}],more:false},{items:[row,row],more:false},
  {items:[row],more:true},{items:Array(21).fill(row),more:false},{items:[{...row,totalMinor:-1}],more:false},
  {items:[{...row,revision:'0'}],more:false},{items:[{...row,handoverMethod:'pickup'}],more:false}])
  assert.ok(!page(p,{stage:'all'}));
 assert.ok(!page({items:[{...row,captainId:0}],more:false},{}));
});
test('monitor accepts every supported state and rejects malformed wire fields',()=>{
 for(const status of ['pending','accepted','ready','completed','cancelled','rejected']){
  assert.ok(filters({status}));
  assert.ok(page({items:[{...row,status}],more:false},{status}));
 }
 for(const stage of ['unassigned','offered','expired','assigned','authorized','picked_up','delivered']){
  assert.ok(filters({stage}));
  assert.ok(page({items:[{...row,deliveryStage:stage}],more:false},{stage}));
 }
 for(const paymentStatus of ['unpaid','not_required','held','released','settled','cash_collected','cash_handed_over','cash_due'])
  assert.ok(page({items:[{...row,paymentStatus}],more:false},{}));
 for(const deliverySource of ['bthwani','store'])
  assert.ok(page({items:[{...row,deliverySource}],more:false},{}));
 const {deliveryStage,...withoutStage}=row;
 assert.ok(page({items:[withoutStage],more:false},{stage:'unassigned'}));
 for(const change of [{id:0},{storeId:0},{storeName:''},{status:'unknown'},{currency:'yer'},
  {totalMinor:-1},{totalMinor:1.1},{revision:'0'},{createdAt:'invalid'},{handoverMethod:'unknown'},
  {deliverySource:'unknown'},{deliveryStage:'unknown'},{paymentStatus:'unknown'},{captainId:0},{customerId:3}])
  assert.ok(!page({items:[{...row,...change}],more:false},{}));
 assert.ok(!page({items:[row],more:false,customer:'private'},{}));
 assert.ok(page({items:Array.from({length:20},(_,i)=>({...row,id:30-i})),more:true},{}));
});
