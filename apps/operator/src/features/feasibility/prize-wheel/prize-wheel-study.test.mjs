import assert from 'node:assert/strict';
import test from 'node:test';
import {drawWheel,estimateWheel} from './prize-wheel-study.ts';

test('wheel estimates use the published distribution and bound the maximum',()=>{
  assert.deepEqual(estimateWheel(100),{expected:4000,maximum:30000});
  assert.throws(()=>estimateWheel(-1));
});
test('draws enforce one participation and cover the largest prize before drawing',()=>{
  const initial={spent:0,draws:[]};
  assert.throws(()=>drawWheel(initial,'a',0,299));
  const first=drawWheel(initial,'a',9999,600);
  assert.equal(first.spent,300);
  assert.throws(()=>drawWheel(first,'a',0,600));
  const second=drawWheel(first,'b',7000,600);
  assert.equal(second.spent,400);
  assert.throws(()=>drawWheel(second,'c',0,600));
  assert.deepEqual(initial,{spent:0,draws:[]});
});
