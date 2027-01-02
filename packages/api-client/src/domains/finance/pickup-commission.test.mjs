import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context);}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {parsePickupCommissionBalances,parsePickupCommissionReceipt,validPickupCommissionRequest}=await import('./pickup-commission-validation.ts');
const input={requestId:'00000000-0000-4000-8000-000000000001',currency:'YER',amountMinor:15};
test('balances require ordered currencies and safe nonnegative amounts',()=>{
 const row={currency:'YER',outstandingMinor:15,availableMinor:20};
 assert.deepEqual(parsePickupCommissionBalances([row]),[row]);
 for(const bad of [null,[row,row],[{...row,availableMinor:-1}],[{...row,outstandingMinor:2**53}],[{...row,currency:'yer'}]])
  assert.throws(()=>parsePickupCommissionBalances(bad),{status:503});
});
test('remittance receipt must match the original durable request',()=>{
 assert.equal(validPickupCommissionRequest(input),true);
 assert.equal(validPickupCommissionRequest({...input,amountMinor:0}),false);
 const receipt={...input,entryId:12};
 assert.deepEqual(parsePickupCommissionReceipt(receipt,input),receipt);
 for(const bad of [{...receipt,amountMinor:14},{...receipt,requestId:'other'},{...receipt,entryId:0}])
  assert.throws(()=>parsePickupCommissionReceipt(bad,input),{status:503});
});
