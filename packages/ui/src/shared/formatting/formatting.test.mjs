import assert from 'node:assert/strict';
import test from 'node:test';
import {orderPackLabel} from './order-measurement.ts';
import {formatProductDateTime} from './product-date-time.ts';

test('order measurement labels use the full quantity',()=>{
 assert.equal(orderPackLabel({kind:'mass',baseAmount:250},3),'إجمالي القياس 750 غ');
 assert.equal(orderPackLabel({kind:'volume',baseAmount:500},2),'إجمالي القياس 1000 مل');
 assert.equal(orderPackLabel(undefined,2),undefined);
 assert.equal(orderPackLabel({kind:'mass',baseAmount:250},0),undefined);
});

test('product timestamps use Aden time and handle invalid values',()=>{
 assert.equal(formatProductDateTime('invalid'),'—');
 assert.equal(formatProductDateTime('2026-12-27T09:00:00Z',true),
  formatProductDateTime('2026-12-27T12:00:00+03:00',true));
});
