const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {auditCatalogBarcodes,readCatalogBarcodes}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/merchant/src/features/catalog/catalog-barcode-audit.js'));

test('deduplicates lookups and distinguishes unavailable from no matches',async()=>{
 const calls=[];
 const result=await auditCatalogBarcodes(['a','b','a','c'],async code=>{
  calls.push(code);
  if(code==='b')throw Error('offline');
  return code==='a'?[7]:[];
 },()=>true);
 assert.deepEqual(calls,['a','b','c']);
 assert.deepEqual(result.get('a'),{kind:'found',ids:[7]});
 assert.deepEqual(result.get('b'),{kind:'unavailable'});
 assert.deepEqual(result.get('c'),{kind:'found',ids:[]});
});
test('export preserves order and fails closed on errors or scope changes',async()=>{
 const ids=[7,2,5];
 assert.deepEqual(await readCatalogBarcodes(ids,async id=>id===2?'':'00012345678905',()=>true),
  ['00012345678905','','00012345678905']);
 await assert.rejects(()=>readCatalogBarcodes(ids,async()=>{throw Error('offline')},()=>true));
 let current=true;
 await assert.rejects(()=>readCatalogBarcodes(ids,async()=>{current=false;return ''},()=>current));
 await assert.rejects(()=>readCatalogBarcodes([1,1],async()=>'',()=>true));
});
test('bounds concurrency and discards responses after scope changes',async()=>{
 let active=0,maximum=0,current=true;
 const result=await auditCatalogBarcodes(Array.from({length:20},(_,i)=>String(i)),async()=>{
  maximum=Math.max(maximum,++active);
  await Promise.resolve();
  current=false;active--;return [1];
 },()=>current);
 assert.equal(maximum,4);
 assert.equal(result.size,0);
 await assert.rejects(()=>auditCatalogBarcodes(Array.from({length:101},(_,i)=>String(i)),async()=>[],()=>true));
});
