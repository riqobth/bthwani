const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const root=path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/catalog');
const {catalogExportChunks}=require(path.join(root,'catalog-export.js'));
const {parseCatalogDocument}=require(path.join(root,'catalog-document.js'));
const row={title:'خبز، "طازج"',unit:'حبة',priceMinor:0,currency:'YER',stockQty:3,available:false};
test('CSV export round trips text, zero price and disabled availability',()=>{
 const [csv]=catalogExportChunks([row]);
 assert.deepEqual(parseCatalogDocument(csv),[row]);
 assert.equal(parseCatalogDocument('title,unit,priceMinor,currency,stockQty\na,b,1,YER,2')[0].available,true);
});
test('CSV export rejects formula and control prefixes without modifying data',()=>{
 for(const title of ['=1+1','+1','-1','@SUM(A1)','  =1','\t=1','＝1','\u200b=1',"'=1"]){
  assert.throws(()=>catalogExportChunks([{...row,title}]));
  assert.throws(()=>catalogExportChunks([{...row,unit:title}]));
 }
 assert.throws(()=>parseCatalogDocument('title,unit,priceMinor,currency,stockQty,available\na,b,1,YER,2,yes'));
});
test('large catalogues split into individually importable files',()=>{
 const chunks=catalogExportChunks(Array(161).fill(row));
 assert.deepEqual(chunks.map(c=>parseCatalogDocument(c).length),[80,80,1]);
});
test('optional barcodes round trip as text and remain aligned across files',()=>{
 const codes=Array(81).fill('');codes[0]='00012345678905';codes[80]='04006381333931';
 const chunks=catalogExportChunks(Array(81).fill(row),codes);
 assert.equal(parseCatalogDocument(chunks[0])[0].gtin,codes[0]);
 assert.equal(parseCatalogDocument(chunks[1])[0].gtin,codes[80]);
 assert.throws(()=>catalogExportChunks([row],[]));
 assert.throws(()=>catalogExportChunks([row],['=1+1']));
});
