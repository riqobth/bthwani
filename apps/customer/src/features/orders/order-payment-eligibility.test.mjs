import test from 'node:test';
import assert from 'node:assert/strict';
import {canPayOrder} from './order-action.ts';

test('payment is offered only for active unpaid orders with an unpaid split',()=>{
 const order={status:'pending',paymentStatus:'unpaid',totalMinor:100};
 for(const status of ['pending','accepted','ready'])assert.equal(canPayOrder({...order,status}),true);
 for(const status of ['completed','cancelled','rejected'])assert.equal(canPayOrder({...order,status}),false);
 assert.equal(canPayOrder({...order,totalMinor:0}),false);
 assert.equal(canPayOrder({...order,paymentStatus:'held'}),false);
 assert.equal(canPayOrder({...order,paymentSplit:{state:'wallet_held'}}),false);
 assert.equal(canPayOrder({...order,paymentSplit:{state:'unpaid'}}),true);
});
