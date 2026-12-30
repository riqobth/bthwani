import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);throw error}
}});
const {parseSyntheticPrizeWheel,syntheticPrizeWheelOperations}=await import('./synthetic-prize-wheel.ts');
const state={budgetPoints:3000,budgetRevision:0,awardedPoints:100,remainingPoints:2900,
 odds:[{points:0,chancesBps:7000},{points:100,chancesBps:2500},{points:300,chancesBps:500}]};
test('wheel state checks budget, odds and synthetic result',()=>{
 assert.deepEqual(parseSyntheticPrizeWheel(state),state);
 for(const bad of [{...state,remainingPoints:3000},{...state,odds:state.odds.slice(1)},
  {...state,result:{prizeUnits:100,remainingBudgetUnits:2900,syntheticOnly:false,commercialActivationPending:true}}]){
  assert.throws(()=>parseSyntheticPrizeWheel(bad),e=>e.status===503);
 }
});
test('operator read cannot contain a personal draw',async()=>{
 const data={...state,result:{prizeUnits:100,remainingBudgetUnits:2900,syntheticOnly:true,commercialActivationPending:true}};
 const ops=syntheticPrizeWheelOperations({api:{GET:async()=>({response:{ok:true},data})},
  writeHeaders:()=>({}),bounded:fn=>fn(new AbortController().signal)});
 assert.deepEqual(await ops.readSyntheticPrizeWheel({}),data);
 await assert.rejects(ops.readOperatorSyntheticPrizeWheel({}),e=>e.status===503);
});

test('budget revisions preserve historical results and configured odds after a reduction',()=>{
 const reduced={...state,budgetPoints:1,budgetRevision:2,awardedPoints:0,remainingPoints:1,
  result:{prizeUnits:300,remainingBudgetUnits:3000,syntheticOnly:true,commercialActivationPending:true}};
 assert.deepEqual(parseSyntheticPrizeWheel(reduced),reduced);
 assert.throws(()=>parseSyntheticPrizeWheel({...reduced,budgetRevision:-1}));
});
test('budget writes validate and send the original request',async()=>{
 const calls=[];
 const ops=syntheticPrizeWheelOperations({api:{PUT:async(...args)=>{calls.push(args);return {response:{ok:true},data:state}}},
  writeHeaders:()=>({}),bounded:fn=>fn(undefined)});
 const body={requestId:'00000000-0000-4000-8000-000000000001',expectedRevision:0,budgetPoints:3000};
 assert.deepEqual(await ops.setOperatorSyntheticPrizeWheelBudget({},body),state);
 assert.deepEqual(calls[0][1].body,body);
 await assert.rejects(ops.setOperatorSyntheticPrizeWheelBudget({},{...body,budgetPoints:0}),e=>e.status===400);
 assert.equal(calls.length,1);
});
