import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

// Source modules use extensionless imports for Metro.
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {addSharedList,addSharedOffers,sameSharedOffers}=await import('./shared-list-cart.ts');
const offer=(id,storeId,priceMinor=100,currency='YER')=>({id,storeId,title:`Product ${id}`,unit:'piece',priceMinor,currency});
const row=(id,storeId,quantity=1)=>({offer:offer(id,storeId),quantity});

test('refresh comparison detects missing or changed public terms',()=>{
 const a=offer(1,2);
 assert.equal(sameSharedOffers([a],[{...a}], [1]),true);
 for(const changed of [[],[{...a,priceMinor:101}],[{...a,title:'Changed'}],[{...a,unit:'box'}],
  [{...a,currency:'USD'}],[{...a,storeId:3}]])
  assert.equal(sameSharedOffers([a],changed,[1]),false);
});
test('merges quantities with the same current terms without mutating the original',()=>{
 const first=addSharedOffers({},[row(1,2,3)],2);
 const second=addSharedOffers(first,[row(1,2,2),row(3,2)],2);
 assert.equal(first[1].raw,'3');
 assert.equal(second[1].raw,'5');
 assert.equal(second[3].raw,'1');
});
test('rejects stale terms, invalid quantities, mixed currency and duplicate offers',()=>{
 const existing=addSharedOffers({},[row(1,2,10000)],2);
 assert.equal(addSharedOffers(existing,[row(1,2)],2),null);
 assert.equal(addSharedOffers(existing,[{offer:offer(1,2,200),quantity:1}],2),null);
 assert.equal(addSharedOffers({},[row(1,3)],2),null);
 assert.equal(addSharedOffers({},[row(1,2,0)],2),null);
 assert.equal(addSharedOffers({},[row(1,2),row(1,2)],2),null);
 assert.equal(addSharedOffers({},[row(1,2),{offer:offer(2,2,100,'USD'),quantity:1}],2),null);
});
test('applies multiple stores together and rejects the whole update on conflict',()=>{
 const stores=addSharedList({},[{storeId:2,rows:[row(1,2)]}]);
 const result=addSharedList(stores,[{storeId:3,rows:[row(4,3)]},{storeId:2,rows:[{offer:offer(1,2,200),quantity:1}]}]);
 assert.equal(result,null);
 assert.equal(stores[3],undefined);
 assert.equal(stores[2][1].raw,'1');
 const next=addSharedList(stores,[{storeId:3,rows:[row(4,3)]},{storeId:2,rows:[row(1,2,2)]}]);
 assert.equal(next[2][1].raw,'3');
 assert.equal(next[3][4].raw,'1');
});
test('enforces the per-Store line limit and exact monetary bounds',()=>{
 const rows=Array.from({length:50},(_,i)=>row(i+1,2));
 const full=addSharedOffers({},rows,2);
 assert.equal(Object.keys(full).length,50);
 assert.equal(addSharedOffers(full,[row(51,2)],2),null);
 assert.equal(Object.keys(full).length,50);
 assert.equal(addSharedOffers({},[{offer:offer(1,2,Number.MAX_SAFE_INTEGER),quantity:2}],2),null);
 assert.equal(addSharedOffers({},[{offer:offer(1,2,Number.MAX_SAFE_INTEGER),quantity:1}],2)[1].raw,'1');
});
test('rejects empty selections and preserves invalid existing draft input',()=>{
 assert.equal(addSharedOffers({},[],2),null);
 const previous=addSharedOffers({},[row(1,2)],2);
 const invalid={...previous,1:{...previous[1],raw:''}};
 assert.equal(addSharedOffers(invalid,[row(1,2)],2),null);
 assert.equal(invalid[1].raw,'');
 assert.equal(addSharedOffers({},[row(1,2,10001)],2),null);
 assert.equal(addSharedList({},[]),null);
 assert.equal(addSharedList({},[{storeId:2,rows:[row(1,2)]},{storeId:2,rows:[row(2,2)]}]),null);
});
test('rejects non-integer quantities even when they could be coerced to a valid draft',()=>{
 for(const quantity of ['1',1.5,NaN,Infinity,Number.MAX_SAFE_INTEGER+1])
  assert.equal(addSharedOffers({},[{offer:offer(1,2),quantity}],2),null);
});

test('rejects closed Offers and quantities above the current purchase limit',()=>{
 const closed={...offer(1,2),orderingHoursOpen:false};
 const limited={...offer(1,2),purchaseLimit:2};
 assert.equal(addSharedOffers({},[{offer:closed,quantity:1}],2),null);
 assert.equal(addSharedOffers({},[{offer:limited,quantity:3}],2),null);
 const existing=addSharedOffers({},[{offer:limited,quantity:2}],2);
 assert.equal(addSharedOffers(existing,[{offer:limited,quantity:1}],2),null);
 assert.equal(existing[1].raw,'2');
 assert.equal(sameSharedOffers([offer(1,2)],[closed],[1]),false);
 assert.equal(sameSharedOffers([limited],[{...limited,purchaseLimit:1}],[1]),false);
});
