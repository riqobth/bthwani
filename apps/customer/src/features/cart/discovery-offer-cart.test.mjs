import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {changeDiscoveryOffer}=await import('./cart.ts');
const offer={id:7,storeId:2,title:'خبز',unit:'رغيف',priceMinor:100,currency:'YER',purchaseLimit:2};

test('discovery adds and removes units while preserving the reviewed offer',()=>{
 const first=changeDiscoveryOffer({},offer,1);
 assert.equal(first[7].raw,'1');
 const second=changeDiscoveryOffer(first,offer,1);
 assert.equal(second[7].raw,'2');
 assert.equal(changeDiscoveryOffer(second,offer,1),null);
 assert.equal(changeDiscoveryOffer(second,offer,-1)[7].raw,'1');
 assert.deepEqual(changeDiscoveryOffer(first,offer,-1),{});
 assert.equal(changeDiscoveryOffer({},offer,-1),null);
 assert.equal(first[7].raw,'1');
});

test('discovery rejects changed prices, closed offers and mixed currencies',()=>{
 const cart=changeDiscoveryOffer({},offer,1);
 assert.equal(changeDiscoveryOffer(cart,{...offer,priceMinor:200},1),null);
 assert.equal(changeDiscoveryOffer(cart,{...offer,orderingHoursOpen:false},1),null);
 assert.equal(changeDiscoveryOffer(cart,{...offer,id:8,currency:'USD'},1),null);
 assert.equal(changeDiscoveryOffer({...cart,7:{...cart[7],raw:'invalid'}},offer,1),null);
 assert.equal(changeDiscoveryOffer(cart,{...offer,priceMinor:200},-1)[7],undefined);
});

test('discovery respects the maximum number of basket lines',()=>{
 const cart={};
 for(let id=1;id<=50;id++)cart[id]={itemId:id,raw:'1',expected:{title:'خبز',unit:'رغيف',priceMinor:100,currency:'YER'}};
 assert.equal(changeDiscoveryOffer(cart,{...offer,id:51},1),null);
});
