import assert from 'node:assert/strict';
import test from 'node:test';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {parseOffer}=await import('./catalog-validation.ts');
const offer={id:1,storeId:4,title:'Product',unit:'piece',priceMinor:100,currency:'YER',centralPickup:true,pickupBranchIds:[]};
test('catalogue identity must be exactly 64 lowercase hexadecimal characters',()=>{
 assert.equal(parseOffer({...offer,catalogIdentityVersion:'a'.repeat(64)}).catalogIdentityVersion,'a'.repeat(64));
 for(const value of ['a'.repeat(64)+'\n','A'.repeat(64),'a'.repeat(63),null])
  assert.throws(()=>parseOffer({...offer,catalogIdentityVersion:value}));
});
