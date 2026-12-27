import assert from 'node:assert/strict';
import test from 'node:test';
import {budgetUsed,createBudget,estimateIntelligencePlan,markUnknown,reserveBudget,settleBudget} from './intelligence-study.ts';

test('unknown requests retain their reservation and settlement is repeatable',()=>{
  const reserved=reserveBudget(createBudget(100),'r1',60);
  const unknown=markUnknown(reserved,'r1');
  assert.equal(budgetUsed(unknown),60);
  assert.throws(()=>reserveBudget(unknown,'r2',41));
  assert.deepEqual(reserveBudget(unknown,'r1',60),unknown);
  assert.throws(()=>reserveBudget(unknown,'r1',61));
  const settled=settleBudget(unknown,'r1',25);
  assert.equal(budgetUsed(settled),25);
  assert.deepEqual(settleBudget(settled,'r1',25),settled);
  assert.throws(()=>settleBudget(settled,'r1',26));
});
test('an overrun stops new reservations and estimates preserve units',()=>{
  const settled=settleBudget(reserveBudget(createBudget(100),'r1',30),'r1',40);
  assert.equal(settled.stopped,true);
  assert.throws(()=>reserveBudget(settled,'r2',1));
  assert.deepEqual(estimateIntelligencePlan({monthlyFee:500,subscribers:10,requestsPerSubscriber:20,maxRequestCost:15}),
    {revenue:5000,maximumCost:3000,contribution:2000});
});
