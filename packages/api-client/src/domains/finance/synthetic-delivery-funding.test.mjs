import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);throw error}
}});
const {parseSyntheticDeliveryFunding}=await import('./synthetic-delivery-funding.ts');

test('synthetic delivery funding accepts only safe conserved YER amounts',()=>{
 const state={currency:'YER',revision:1,capMinor:1000,reservedMinor:400};
 assert.deepEqual(parseSyntheticDeliveryFunding(state),state);
 for(const changed of [{currency:'USD'},{revision:0},{capMinor:0},{reservedMinor:1001},
  {reservedMinor:-1},{capMinor:Number.MAX_SAFE_INTEGER+1},{extra:true}]){
  assert.throws(()=>parseSyntheticDeliveryFunding({...state,...changed}));
 }
});
