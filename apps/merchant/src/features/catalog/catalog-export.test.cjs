const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {catalogExportChunks}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/catalog/catalog-export.js'));
const row={title:'خبز، "طازج"',unit:'حبة',priceMinor:0,currency:'YER',stockQty:3,available:false};
test('CSV export preserves quotes, zero price and disabled availability',()=>{
 const [csv]=catalogExportChunks([row]);
 assert.equal(csv,'\uFEFFtitle,unit,priceMinor,currency,stockQty,available\r\n"خبز، ""طازج""","حبة",0,YER,3,false\r\n');
});
test('CSV export rejects formula and control prefixes without modifying data',()=>{
 for(const title of ['=1+1','+1','-1','@SUM(A1)','  =1','\t=1','＝1','\u200b=1',"'=1"]){
  assert.throws(()=>catalogExportChunks([{...row,title}]));
  assert.throws(()=>catalogExportChunks([{...row,unit:title}]));
 }
});
test('large Store offers split into bounded files',()=>{
 const chunks=catalogExportChunks(Array(161).fill(row));
 assert.deepEqual(chunks.map(c=>c.split('\r\n').length-2),[80,80,1]);
});
test('optional barcodes remain aligned across files',()=>{
 const codes=Array(81).fill('');codes[0]='00012345678905';codes[80]='04006381333931';
 const chunks=catalogExportChunks(Array(81).fill(row),codes);
 assert.ok(chunks[0].includes(',00012345678905\r\n'));
 assert.ok(chunks[1].includes(',04006381333931\r\n'));
 assert.throws(()=>catalogExportChunks([row],[]));
 assert.throws(()=>catalogExportChunks([row],['=1+1']));
});
