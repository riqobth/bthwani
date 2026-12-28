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
 {itemId:1,title:'Original',unit:'piece',unitPriceMinor:100,quantity:2},
 {itemId:2,title:'Withdrawn',unit:'piece',unitPriceMinor:100,quantity:1},
]};
const offer={id:1,storeId:4,title:'Current',unit:'box',priceMinor:150,currency:'YER'};
const rows=reorderRows(historical,[offer,{...offer,id:2,storeId:5}]);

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
 assert.deepEqual(next[1].expected,{title:'Current',unit:'box',priceMinor:150,currency:'YER'});
 assert.deepEqual(empty,{});
 for(const selected of [[],[2],[1,2],[1,99]])
  assert.equal(mergeReorder(empty,rows,new Set(selected),quantities),null);
 assert.equal(mergeReorder(empty,rows,new Set([1]),new Map([[1,'']])),null);
 assert.equal(mergeReorder(empty,rows,new Set([1]),new Map()),null);
 const stale={1:{...next[1],expected:{...next[1].expected,priceMinor:100}}};
 assert.equal(mergeReorder(stale,rows,new Set([1]),quantities),null);
});
