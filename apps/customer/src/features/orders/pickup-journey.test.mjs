import test from 'node:test';
import assert from 'node:assert/strict';
import {canReviewPickupReplacement,canRequestPickupReplacement} from './pickup-journey.ts';

test('delivery replacement requires cancellation before a new pickup review',()=>{
 for(const status of ['pending','accepted','ready','completed','rejected','cancelled']){
  assert.equal(canReviewPickupReplacement({status,handoverMethod:'delivery'}),status==='cancelled');
  assert.equal(canRequestPickupReplacement({status,handoverMethod:'delivery'}),['pending','accepted','ready'].includes(status));
  assert.equal(canReviewPickupReplacement({status,handoverMethod:'pickup'}),false);
  assert.equal(canRequestPickupReplacement({status,handoverMethod:'pickup'}),false);
 }
});
