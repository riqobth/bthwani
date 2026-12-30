import assert from 'node:assert/strict';
import test from 'node:test';
import {giftReceiptText} from './gift-receipt-text.ts';

test('gift receipt includes only the intended message and item quantities',()=>{
 const order={status:'completed',id:987654,customer:'private',totalMinor:98765,currency:'YER',
  items:[{title:'تمر',quantity:2,unit:'علبة',unitPriceMinor:98765,preparationNote:'private'},
   {title:'عسل',measuredQuantity:{requestedBase:500,baseUnit:'غ',rateMinor:76543,amountMinor:12345}}]};
 const text=giftReceiptText(order,'كل عام وأنت بخير');
 assert.equal(text,'بثواني · إيصال هدية\n\nكل عام وأنت بخير\n\nتمر · 2 علبة\nعسل · 500 غ');
 for(const secret of ['987654','98765','YER','private','76543','12345'])assert.ok(!text.includes(secret));
});
test('cancelled and rejected orders cannot produce a gift receipt',()=>{
 for(const status of ['cancelled','rejected'])assert.equal(giftReceiptText({status,items:[{title:'item'}]}),null);
 assert.equal(giftReceiptText({status:'pending',items:[]}),null);
});
