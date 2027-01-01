import test from 'node:test';
import assert from 'node:assert/strict';
import {matchesOrderHold} from './order-hold-receipt.ts';

const order={id:1,totalMinor:100,currency:'YER'};
const entry={entryId:2,referenceType:'order_hold',referenceId:1,currency:'YER',amountMinor:100};
const split={walletMinor:40,cashMinor:60,currency:'YER',state:'unpaid'};
test('hold receipt covers only the wallet share of a mixed order',()=>{
 assert.equal(matchesOrderHold(order,entry),true);
 assert.equal(matchesOrderHold({...order,paymentSplit:split},{...entry,amountMinor:40}),true);
 assert.equal(matchesOrderHold({...order,paymentSplit:split},entry),false);
 assert.equal(matchesOrderHold(order,{...entry,amountMinor:40}),false);
});
test('hold receipt rejects mismatched identity, currency and split terms',()=>{
 for(const patch of [{entryId:0},{referenceId:2},{currency:'USD'},{referenceType:'order_release'}]){
  assert.equal(matchesOrderHold(order,{...entry,...patch}),false);
 }
 for(const patch of [{cashMinor:59},{walletMinor:0},{currency:'USD'},{state:'wallet_held'}]){
  assert.equal(matchesOrderHold({...order,paymentSplit:{...split,...patch}},{...entry,amountMinor:40}),false);
 }
});
