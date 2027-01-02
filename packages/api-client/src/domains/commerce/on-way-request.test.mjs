import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {parseReviewedCheckout}=await import('./commerce-validation.ts');
const {parseTasks}=await import('../fulfillment/fulfillment-validation.ts');
const delivery={requestId:'00000000-0000-4000-8000-000000000001',storeId:1,
 items:[{itemId:2,quantity:1,expected:{title:'خبز',unit:'عبوة',priceMinor:100,currency:'YER'}}],
 expectedTotalMinor:100,handoverMethod:'delivery',deliverySource:'bthwani',
 deliveryDestination:{serviceAreaId:1,address:'شارع',recipientName:'عميل'}};
test('on-way requests survive reviewed checkout without affecting the payable amount',()=>{
 const request='أخبرني عند الوصول';
 const result=parseReviewedCheckout({...delivery,onTheWayRequest:request},400);
 assert.equal(result.onTheWayRequest,request);
 assert.equal(result.expectedTotalMinor,100);
 for(const text of ['', ' نص', 'نص\nآخر','أ'.repeat(301),null])
  assert.throws(()=>parseReviewedCheckout({...delivery,onTheWayRequest:text},400));
 assert.throws(()=>parseReviewedCheckout({...delivery,deliverySource:'store',onTheWayRequest:request},400));
});
test('only assigned platform missions can contain an on-way request',()=>{
 const task={orderId:10,storeId:3,revision:'4',stage:'assigned',deliverySource:'bthwani',onTheWayRequest:'أخبرني عند الوصول'};
 assert.equal(parseTasks([task])[0].onTheWayRequest,task.onTheWayRequest);
 assert.throws(()=>parseTasks([{...task,stage:'offered',offerSeconds:30}]),{status:503});
 assert.throws(()=>parseTasks([{...task,deliverySource:'store'}]),{status:503});
 assert.throws(()=>parseTasks([{...task,onTheWayRequest:''}]),{status:503});
});
