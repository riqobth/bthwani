import assert from 'node:assert/strict';
import test from 'node:test';
import {measuredCheckoutBody,measuredPaymentModes} from './measured-checkout.ts';

test('measured checkout and recovery retain the reviewed preparation note and identity',()=>{
 const offer={itemId:9,title:'Dates',currency:'YER'};
 const measurement={requestedBase:500,baseUnit:'g',amountMinor:100,currency:'YER'};
 const pickup={type:'central',name:'Store',city:'Sanaa',address:'Street'};
 const note={text:'No sugar',identityVersion:'a'.repeat(64)};
 const body=measuredCheckoutBody(1,offer,measurement,pickup,'request',{},note);
 assert.equal(body.paymentMode,'wallet');
 assert.deepEqual(body.items[0].preparationNote,note);
 assert.deepEqual(body,measuredCheckoutBody(1,offer,measurement,pickup,'request',{},note));
 assert.equal(Object.hasOwn(measuredCheckoutBody(1,offer,measurement,pickup,'request',{}).items[0],'preparationNote'),false);
});

test('measured checkout preserves the reviewed pickup payment split on recovery',()=>{
 const offer={itemId:1,title:'Product'};
 const measurement={requestedBase:1000,baseUnit:'g',amountMinor:100,currency:'USD'};
 const pickup={type:'central',name:'Store',city:'City',address:'Street'};
 const payment={paymentMode:'mixed',walletMinor:40,riskConfirmed:true};
 const body=measuredCheckoutBody(1,offer,measurement,pickup,'request',{},undefined,undefined,undefined,payment);
 assert.equal(body.paymentMode,'mixed');
 assert.equal(body.walletMinor,40);
 assert.equal(body.riskConfirmed,true);
});

test('measured payment options follow current readiness and funding',()=>{
 assert.deepEqual(measuredPaymentModes('pickup_choice',false),['cash','mixed','wallet']);
 assert.deepEqual(measuredPaymentModes('pickup_choice',true),['wallet']);
 assert.deepEqual(measuredPaymentModes('pickup_cash',true),[]);
 assert.deepEqual(measuredPaymentModes('choice',false),['wallet']);
 for(const state of [undefined,'failed','agreement_gap','mixed','cash'])
  assert.deepEqual(measuredPaymentModes(state,false),[]);
});
