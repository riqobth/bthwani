import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {parseOfferComparison}=await import('./offer-comparison.ts');
const offer={storeId:1,itemId:2,title:'عسل',unit:'عبوة',priceMinor:10,currency:'YER',attributes:{'المنشأ':'محلي','عضوي':true}};
test('validates public comparison identities, attributes and measurement',()=>{
 assert.deepEqual(parseOfferComparison(offer,1,2),offer);
 assert.equal(parseOfferComparison({...offer,measurement:'mass'},1,2).measurement,'mass');
 for(const value of [{...offer,itemId:3},{...offer,stockQty:5},{...offer,attributes:{x:[]}},{...offer,measurement:'unknown'},{...offer,measurement:['mass']},{...offer,attributes:[]},{...offer,priceMinor:-1}]){
  assert.throws(()=>parseOfferComparison(value,1,2));
 }
});
