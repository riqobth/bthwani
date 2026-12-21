const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {parseCatalogueImport}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/operator/src/features/catalog/catalogue-import.js'));

test('parses valid CSV with BOM, CRLF, quoted commas and blank lines',()=>{
 const rows=parseCatalogueImport(
  '\uFEFFtitle,brand,label,gtin\r\n'
  +'"عصير, برتقال",علامة اختبار,عبوة 1 لتر,\r\n'
  +'\r\n'
  +'ماء نقي,,عبوة صغيرة,00012345678905\r\n\r\n'
 );
 assert.deepEqual(rows,[
  {title:'عصير, برتقال',brand:'علامة اختبار',label:'عبوة 1 لتر',gtin:''},
  {title:'ماء نقي',brand:'',label:'عبوة صغيرة',gtin:'00012345678905'},
 ]);
});

test('rejects wrong header, empty body, duplicate identities and duplicate GTINs',()=>{
 assert.throws(()=>parseCatalogueImport('name,brand,label,gtin\nماء,,عبوة,'),/title,brand,label,gtin/);
 assert.throws(()=>parseCatalogueImport('title,brand,label,gtin\n\n'),/title,brand,label,gtin/);
 assert.throws(()=>parseCatalogueImport('title,brand,label,gtin\nماء,علامة,عبوة,\nماء,علامة,عبوة,'),/الصف 3/);
 assert.throws(()=>parseCatalogueImport('title,brand,label,gtin\nماء,أ,1 لتر,00012345678905\nعصير,ب,1 لتر,00012345678905'),/الصف 3/);
});

test('rejects malformed quoting, control characters, invalid GTIN and oversized row counts',()=>{
 assert.throws(()=>parseCatalogueImport('title,brand,label,gtin\n"ماء,,عبوة,'),/غير صالح/);
 assert.throws(()=>parseCatalogueImport('title,brand,label,gtin\nماء,أ,عبوة,1234'),/الصف 2/);
 assert.throws(()=>parseCatalogueImport('title,brand,label,gtin\nماء\t,أ,عبوة,'),/الصف 2/);
 const many=['title,brand,label,gtin',...Array.from({length:101},(_,i)=>`منتج ${i},علامة,وحدة,`)].join('\n');
 assert.throws(()=>parseCatalogueImport(many),/100/);
});

test('reports original CSV line number when a row after a blank line is invalid',()=>{
 assert.throws(()=>parseCatalogueImport('title,brand,label,gtin\nماء,أ,عبوة,\n\nماء,أ,عبوة,'),/الصف 4/);
});
