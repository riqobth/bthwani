import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {mergeReorder,reorderRows}=await import('./reorder.ts');
const historical={storeId:4,currency:'YER',items:[
 {itemId:1,title:'Original',unit:'piece',unitPriceMinor:100,quantity:2,catalogIdentityVersion:'a'.repeat(64)},
 {itemId:2,title:'Withdrawn',unit:'piece',unitPriceMinor:100,quantity:1},
]};
const offer={id:1,storeId:4,title:'Current',unit:'box',priceMinor:150,currency:'YER',catalogIdentityVersion:'a'.repeat(64)};
const rows=reorderRows(historical,[offer,{...offer,id:2,storeId:5}]);

test('only a matching captured catalogue identity can be selected by default',()=>{
 const version='a'.repeat(64),other='b'.repeat(64);
 const line={itemId:1,title:'Current',unit:'box',unitPriceMinor:150,quantity:1,catalogIdentityVersion:version};
 const order={storeId:4,currency:'YER',items:[line]};
 assert.equal(reorderRows(order,[{...offer,catalogIdentityVersion:version}])[0].state,'available');
 assert.equal(reorderRows(order,[{...offer,catalogIdentityVersion:other}])[0].state,'changed');
 assert.equal(reorderRows({...order,items:[{...line,catalogIdentityVersion:undefined}]},[offer])[0].state,'unverified');
});

test('historical rows distinguish changed terms and withdrawn offers in the owning Store',()=>{
 assert.deepEqual(rows.map(row=>row.state),['changed','unavailable']);
 assert.equal(rows[0].line.title,'Original');
 assert.equal(rows[0].offer.title,'Current');
 assert.equal(rows[1].offer,undefined);
});
test('cart merge requires every selected offer to be known, available and reviewed at a valid quantity',()=>{
 const empty={};
 const quantities=new Map([[1,'٢'],[2,'1']]);
 const next=mergeReorder(empty,rows,new Set([1]),quantities);
 assert.equal(next[1].raw,'2');
 assert.deepEqual(next[1].expected,{title:'Current',unit:'box',priceMinor:150,currency:'YER',catalogIdentityVersion:'a'.repeat(64)});
 assert.deepEqual(empty,{});
 for(const selected of [[],[2],[1,2],[1,99]])
  assert.equal(mergeReorder(empty,rows,new Set(selected),quantities),null);
 assert.equal(mergeReorder(empty,rows,new Set([1]),new Map([[1,'']])),null);
 assert.equal(mergeReorder(empty,rows,new Set([1]),new Map()),null);
 const stale={1:{...next[1],expected:{...next[1].expected,priceMinor:100}}};
 assert.equal(mergeReorder(stale,rows,new Set([1]),quantities),null);
});

test('legacy cart review binds the current identity and retires only the reviewed basket',async()=>{
 const {reviewCart,retireReviewedCart}=await import('./cart.ts');
 const cart={1:{itemId:1,raw:'2',expected:{title:'Current',unit:'box',priceMinor:150,currency:'YER'}}};
 const review=reviewCart(cart,[offer]);
 assert.equal(review.valid,true);
 assert.equal(review.items[0].expected.catalogIdentityVersion,offer.catalogIdentityVersion);
 assert.deepEqual(retireReviewedCart(cart,review.items),{});
 const changed={1:{...cart[1],expected:{...cart[1].expected,catalogIdentityVersion:'b'.repeat(64)}}};
 assert.equal(retireReviewedCart(changed,review.items),changed);
});
