import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {parseOrderProductRatings}=await import('./product-ratings.ts');
const item={productId:3,title:'خبز',score:null,revision:null};
test('product ratings validate identity and revision independently',()=>{
 assert.deepEqual(parseOrderProductRatings({orderId:4,items:[item]},4),{orderId:4,items:[item]});
 for(const items of [[item,item],[{...item,score:5}],[{...item,score:0,revision:'1'}],
  [{...item,score:2,revision:'9223372036854775807'}],[{...item,productId:0}]]){
  assert.throws(()=>parseOrderProductRatings({orderId:4,items},4));
 }
 assert.throws(()=>parseOrderProductRatings({orderId:5,items:[]},4));
});
