const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {searchStores}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/stores/store-search.js'));
const rows=Object.freeze([
 Object.freeze({id:7,name:'متجر صنعاء'}),
 Object.freeze({id:17,name:'Aden Market'}),
 Object.freeze({id:42,name:'متجر عدن'})
]);
test('blank search preserves authorized source list',()=>{
 assert.strictEqual(searchStores(rows,''),rows);
 assert.strictEqual(searchStores(rows,'  '),rows);
});
test('Arabic and case-insensitive Latin substring search',()=>{
 assert.deepEqual(searchStores(rows,'متجر'),[rows[0],rows[2]]);
 assert.deepEqual(searchStores(rows,'  ADEN  '),[rows[1]]);
});
test('exact ID search supports Arabic and Persian digits',()=>{
 for(const q of ['7','٧','۷'])assert.deepEqual(searchStores(rows,q),[rows[0]]);
 assert.deepEqual(searchStores(rows,'١٧'),[rows[1]]);
 assert.deepEqual(searchStores(rows,'۴۲'),[rows[2]]);
});
test('no result and empty authorized scope stay empty',()=>{
 assert.deepEqual(searchStores(rows,'99'),[]);
 assert.deepEqual(searchStores([],'متجر'),[]);
});
test('search does not mutate, reorder, or invent authorized rows',()=>{
 assert.deepEqual(searchStores(rows,'متجر'),[rows[0],rows[2]]);
 assert.deepEqual(rows.map(s=>s.id),[7,17,42]);
});
