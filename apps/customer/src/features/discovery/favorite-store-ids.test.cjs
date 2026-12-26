const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {readFavoriteStoreIds}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/customer/src/features/discovery/favorite-store-ids.js'));

test('favorite Store filtering reads every descending page',async()=>{
 const calls=[];
 const ids=await readFavoriteStoreIds(async before=>{
  calls.push(before);
  return before===undefined?{items:[{storeId:9},{storeId:6}],more:true}:
   {items:[{storeId:4},{storeId:1}],more:false};
 },()=>true);
 assert.deepEqual(calls,[undefined,6]);
 assert.deepEqual([...ids],[9,6,4,1]);
});

test('cancelled, failed and malformed favorite reads never return partial results',async()=>{
 let active=true;
 assert.equal(await readFavoriteStoreIds(async()=>{active=false;return {items:[{storeId:3}],more:true}},()=>active),undefined);
 await assert.rejects(readFavoriteStoreIds(async()=>{throw new Error('offline')},()=>true),/offline/);
 await assert.rejects(readFavoriteStoreIds(async()=>({items:[],more:true}),()=>true),/cursor/);
 await assert.rejects(readFavoriteStoreIds(async()=>({items:[{storeId:3},{storeId:3}],more:false}),()=>true),/cursor/);
 await assert.rejects(readFavoriteStoreIds(async()=>({items:[{storeId:3}],more:true}),()=>true),/cursor/);
});
