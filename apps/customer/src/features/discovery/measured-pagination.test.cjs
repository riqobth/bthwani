const test=require('node:test');
const assert=require('node:assert/strict');
const {hasNextMeasuredPage,appendMeasuredPage}=require('./measured-pagination.ts');
test('measured pages stop after a short or empty response',()=>{
 for(const count of [0,1,23])assert.equal(hasNextMeasuredPage(count),false);
 assert.equal(hasNextMeasuredPage(24),true);
 const first=Array.from({length:24},(_,i)=>i+1);
 const second=Array.from({length:24},(_,i)=>i+25);
 assert.deepEqual(appendMeasuredPage(first,[]),{items:first,hasMore:false});
 const full=appendMeasuredPage(first,second);
 assert.equal(full.items.length,48);
 assert.equal(full.hasMore,true);
 assert.deepEqual(appendMeasuredPage(full.items,[]),{items:full.items,hasMore:false});
 assert.equal(appendMeasuredPage(first,[25]).hasMore,false);
});
