import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {validUnsafeLotStop,parseLotBalance,validReviewedLots}=await import('./inventory-lots-validation.ts');

const id='00000000-0000-4000-8000-000000000001';
test('unsafe stops require a stable identity and a bounded explicit reason',()=>{
 const input={requestId:id,lotId:id,reason:'تلف مؤكد'};
 assert.equal(validUnsafeLotStop(input),true);
 for(const invalid of [{...input,reason:' '},{...input,reason:'x'.repeat(241)},
  {...input,reason:'x\ny'},{...input,lotId:'bad'},{...input,extra:true}])
  assert.equal(validUnsafeLotStop(invalid),false);
});
test('held and stopped lots remain visible with zero physical availability',()=>{
 const balance={id,lotId:id,stockId:id,branchId:null,code:'A',expiresOn:null,unit:'unit',quantity:0,stopped:true};
 assert.equal(parseLotBalance(balance).quantity,0);
 assert.throws(()=>parseLotBalance({...balance,stopped:undefined}));
 const review={lotId:id,code:'A',unit:'unit',expiresOn:null,quantity:2,stopped:true};
 assert.equal(validReviewedLots([review],null),true);
 assert.equal(validReviewedLots([{...review,stopped:false}],null),false);
});
