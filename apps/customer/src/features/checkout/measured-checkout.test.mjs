import assert from 'node:assert/strict';
import test from 'node:test';
import {measuredCheckoutBody} from './measured-checkout.ts';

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
