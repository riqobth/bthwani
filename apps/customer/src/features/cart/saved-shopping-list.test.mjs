import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {appendCartItems,draftListValue,listDraft,listWriteOutcome}=await import('./saved-shopping-list.ts');
const list={id:'00000000-0000-4000-8000-000000000001',name:'قائمة',items:[{storeId:2,itemId:3,quantity:2}]};

test('drafts preserve the original list and validate quantities and names',()=>{
 const draft=listDraft(list);
 assert.deepEqual(draftListValue(draft),list);
 assert.equal(draftListValue({...draft,name:'  قائمة جديدة  '}).name,'قائمة جديدة');
 for(const name of ['', ' '.repeat(3),'x'.repeat(81),'a\u0001b'])assert.equal(draftListValue({...draft,name}),null);
 for(const raw of ['', '0','10001','1.5','NaN'])assert.equal(draftListValue({...draft,items:[{...draft.items[0],raw}]}),null);
 assert.equal(draftListValue({...draft,items:[{...draft.items[0],raw:'٣'}]}).items[0].quantity,3);
 assert.equal(draftListValue({...draft,items:[]}),null);
 assert.deepEqual(list.items,[{storeId:2,itemId:3,quantity:2}]);
});
test('adds only new cart lines without changing existing quantities or exceeding limits',()=>{
 const draft=listDraft(list);
 const updated=appendCartItems(draft,[{storeId:2,itemId:3,quantity:8},{storeId:4,itemId:5,quantity:1}]);
 assert.equal(updated.items[0].raw,'2');
 assert.equal(updated.items[1].raw,'1');
 assert.equal(appendCartItems(draft,[{storeId:2,itemId:3,quantity:1}]),null);
 assert.equal(appendCartItems(draft,Array.from({length:11},(_,i)=>({storeId:i+10,itemId:i+10,quantity:1}))),null);
});
test('readback distinguishes a committed response, a safe retry and a concurrent edit',()=>{
 const desired={revision:'5',lists:[list]};
 assert.equal(listWriteOutcome(desired,{revision:'6',lists:[list]}),'saved');
 assert.equal(listWriteOutcome(desired,{revision:'5',lists:[]}),'retry');
 assert.equal(listWriteOutcome(desired,{revision:'6',lists:[]}),'conflict');
 assert.equal(listWriteOutcome(desired,{revision:'7',lists:[list]}),'conflict');
});
