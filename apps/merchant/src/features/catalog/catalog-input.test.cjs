const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {parseCatalogInteger}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/catalog/catalog-input.js'));
test('catalog integer separates empty from exact zero and rejects non-integer syntax',()=>{
 for(const s of ['', ' ', '1e3','0x10','1.5','-1','+1','Infinity','2147483648','9007199254740993'])
  assert.equal(parseCatalogInteger(s,0,2147483647),null,s);
 for(const s of ['0','٠','۰',' 00 '])assert.equal(parseCatalogInteger(s,0,2147483647),0,s);
 assert.equal(parseCatalogInteger('١٢٣',1,2147483647),123);
 assert.equal(parseCatalogInteger('۱۲۳',1,2147483647),123);
 assert.equal(parseCatalogInteger('0',1,Number.MAX_SAFE_INTEGER),null);
 assert.equal(parseCatalogInteger('2147483647',0,2147483647),2147483647);
});
