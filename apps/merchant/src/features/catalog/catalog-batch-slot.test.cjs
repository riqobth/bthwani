const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {catalogBatchSlot}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/merchant/src/features/catalog/catalog-batch-slot.js'));
const scope='a'.repeat(64);
const rows=[1,2].map(n=>({requestId:'aaaaaaaa-aaaa-4aaa-8aaa-00000000000'+n,
 title:'خبز '+n,unit:'حبة',priceMinor:250,currency:'YER',stockQty:10,available:true}));
function fixture(){
 const data=new Map();
 return {data,storage:{read:k=>data.get(k)??null,write:(k,v)=>data.set(k,v),clear:k=>data.delete(k)}};
}
test('restores exact commands and progress only in the original scope and Store',()=>{
 const {storage}=fixture();
 const slot=catalogBatchSlot(scope,7,storage,'native');
 assert.equal(slot.start(rows),true);
 assert.equal(slot.start(rows),false);
 assert.equal(slot.advance(rows[0].requestId,1),true);
 assert.equal(slot.advance(rows[0].requestId,1),false);
 assert.deepEqual(catalogBatchSlot(scope,7,storage,'native').read(),{commands:rows,completed:1});
 assert.equal(catalogBatchSlot('b'.repeat(64),7,storage,'native').read(),null);
 assert.equal(catalogBatchSlot(scope,8,storage,'native').read(),null);
 assert.equal(slot.clear(rows[1].requestId),false);
 assert.equal(slot.clear(rows[0].requestId),true);
 assert.equal(slot.read(),null);
});
test('damaged storage and interrupted writes cannot start an unsafe batch',()=>{
 const {storage,data}=fixture();
 const slot=catalogBatchSlot(scope,7,storage);
 assert.equal(slot.start([{...rows[0],stockQty:-1}]),false);
 assert.equal(slot.start([rows[0],rows[0]]),false);
 let writes=0;
 const broken=catalogBatchSlot(scope,7,{...storage,write(k,v){if(++writes===2)throw Error();storage.write(k,v)}});
 assert.equal(broken.start(rows),false);
 assert.equal(slot.read(),null);
 assert.equal(slot.start(rows),true);
 const rowKey=[...data.keys()].find(k=>k.endsWith('.1'));
 data.set(rowKey,'broken');
 assert.equal(slot.read(),'unavailable');
});
