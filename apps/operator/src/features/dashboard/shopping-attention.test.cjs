const {test}=require('node:test');
const assert=require('node:assert/strict');
const {shoppingAttention}=require('./shopping-attention.ts');

test('shopping attention selects only delivered evidence requiring policy and bounds the page',()=>{
 const items=Array.from({length:8},(_,i)=>({evidenceId:20-i,outcome:i===1?'returned':'delivered',
  settlementState:i===1?'not_delivered':'policy_required'}));
 const source=structuredClone(items);
 const result=shoppingAttention({items,next:null});
 assert.deepEqual(result.items.map(i=>i.evidenceId),[20,18,17,16,15]);
 assert.equal(result.more,true);
 assert.deepEqual(items,source);
});

test('an older page is possible even when the current page has only returns',()=>{
 const returned={evidenceId:3,outcome:'returned',settlementState:'not_delivered'};
 assert.deepEqual(shoppingAttention({items:[returned],next:3}),{items:[],more:true});
 assert.deepEqual(shoppingAttention({items:[returned],next:null}),{items:[],more:false});
});
