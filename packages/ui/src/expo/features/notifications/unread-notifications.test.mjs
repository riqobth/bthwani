import assert from 'node:assert/strict';
import test from 'node:test';
const {hasUnreadNotification}=await import('./unread-notifications.ts');
test('finds unread items across pages with numeric and UUID cursors',async()=>{
 const seen=[];
 assert.equal(await hasUnreadNotification(async cursor=>{
  seen.push(cursor);
  return cursor===undefined?{items:[{read:true}],next:'abc'}:{items:[{read:false}],next:null};
 }),true);
 assert.deepEqual(seen,[undefined,'abc']);
 assert.equal(await hasUnreadNotification(async()=>({items:[{read:true}],next:null})),false);
});
test('rejects repeated cursors and propagates unavailable reads',async()=>{
 await assert.rejects(()=>hasUnreadNotification(async()=>({items:[],next:1})),/Invalid notification cursor/);
 await assert.rejects(()=>hasUnreadNotification(async()=>{throw Error('denied')}),/denied/);
});
