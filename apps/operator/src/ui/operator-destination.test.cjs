const {test}=require('node:test');
const assert=require('node:assert/strict');
const {operatorDestination}=require('./operator-destination.ts');

test('analytics destinations select the matching workspace views',()=>{
 for(const [key,view] of [['stores','published'],['captains','active'],['ledger','unsettled'],['support','open']]){
  assert.ok(operatorDestination(key,undefined,undefined,undefined,view)===`/${key}?view=${view}`,key);
 }
 for(const [key,view] of [['stores','active'],['captains','published'],['ledger','open'],['support','unsettled'],['overview','published']]){
  assert.ok(operatorDestination(key,undefined,undefined,undefined,view)===`/${key}`,key);
 }
});

test('existing destinations retain their exact targets and filters',()=>{
 const cases=[
  [['order-monitor',undefined,7,'completed'],'/order-monitor?storeId=7&status=completed'],
  [['order-monitor',undefined,7],'/order-monitor?storeId=7'],
  [['order-monitor',42],'/order-monitor?orderId=42&open=1'],
  [['order-monitor'],'/order-monitor'],
  [['dispatch-monitor'],'/dispatch-monitor'],
  [['dispatch-monitor',42],'/dispatch-monitor?orderId=42&open=1'],
  [['ledger',42],'/ledger?orderId=42'],
  [['ledger',undefined,7],'/ledger?storeId=7'],
  [['captains',42],'/captains?personId=42'],
  [['marketing-campaigns',42],'/marketing-campaigns?campaign=42'],
  [['support',42],'/support/42'],
  [['stores',12],'/stores/12'],
  [['appearance-merchant'],'/appearance/merchant'],
  [['analytics'],'/analytics'],
 ];
 for(const [args,expected] of cases)assert.ok(operatorDestination(...args)===expected,expected);
});

test('shopping evidence referrals use an evidence identity rather than a Store order identity',()=>{
 assert.equal(operatorDestination('ledger',42,undefined,undefined,'shopping-evidence'),
  '/ledger?view=shopping-evidence&evidenceId=42');
 assert.equal(operatorDestination('ledger',undefined,undefined,undefined,'shopping-evidence'),
  '/ledger?view=shopping-evidence');
 assert.equal(operatorDestination('ledger',42),'/ledger?orderId=42');
});

test('expired offer attention opens the matching dispatch filters',()=>{
 assert.equal(operatorDestination('dispatch-monitor',undefined,undefined,undefined,'expired-offers'),
  '/dispatch-monitor?status=ready&stage=expired');
 assert.equal(operatorDestination('dispatch-monitor',42),'/dispatch-monitor?orderId=42&open=1');
});

test('overview shortcuts open the pending and unassigned queues',()=>{
 assert.equal(operatorDestination('order-monitor',undefined,undefined,'pending'),'/order-monitor?status=pending');
 assert.equal(operatorDestination('dispatch-monitor',undefined,undefined,undefined,'unassigned-deliveries'),
  '/dispatch-monitor?status=ready&stage=unassigned');
});
