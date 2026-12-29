import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {parseReplenishmentEvidence}=await import('./replenishment-validation.ts');
const evidence={storeId:1,itemId:2,stockId:'00000000-0000-4000-8000-000000000001',
 unit:'unit',historyDays:3,unitEpoch:'0',available:'5',consumed:'10',confirmedTransfers:'4',
 incoming:'0',unverifiedOrders:'0'};
test('confirmed internal transfers are required and validated',()=>{
 assert.deepEqual(parseReplenishmentEvidence(evidence),evidence);
 for(const confirmedTransfers of [undefined,'-1','01',4,'1'.repeat(31)])
  assert.throws(()=>parseReplenishmentEvidence({...evidence,confirmedTransfers}));
});
