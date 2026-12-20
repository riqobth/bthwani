const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { parseCatalogDocument, catalogTemplate } = require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/merchant/src/features/catalog/catalog-document.js'));
const header = 'title,unit,priceMinor,currency,stockQty';
test('reads optional barcode cells without losing leading zeros',()=>{
  assert.deepEqual(parseCatalogDocument(header+',available,gtin\na,b,1,YER,2,false,012345678905\n'),[
    {title:'a',unit:'b',priceMinor:1,currency:'YER',stockQty:2,available:false,gtin:'012345678905'}
  ]);
  assert.deepEqual(parseCatalogDocument(header+',gtin\na,b,1,YER,2,\n'),[
    {title:'a',unit:'b',priceMinor:1,currency:'YER',stockQty:2,available:true}
  ]);
  for(const suffix of [',gtin,available\na,b,1,YER,2,01234567,true',
    ',gtin\na,b,1,YER,2,1.234e11',',gtin\na,b,1,YER,2,123']) {
    assert.throws(()=>parseCatalogDocument(header+suffix));
  }
});
test('downloadable template is directly importable', () => {
  assert.deepEqual(parseCatalogDocument(catalogTemplate), [
    { title: 'خبز عربي', unit: 'رغيف', priceMinor: 250, currency: 'YER', stockQty: 10, available: true }
  ]);
});
test('reads bounded UTF-8 CSV with BOM, quotes and CRLF', () => {
  assert.deepEqual(parseCatalogDocument('\uFEFF' + header + '\r\n"خبز, طازج","حبة ""كبيرة""",250,YER,3\r\n'),
    [{ title: 'خبز, طازج', unit: 'حبة "كبيرة"', priceMinor: 250, currency: 'YER', stockQty: 3, available: true }]);
});
test('rejects malformed, incomplete, oversized and unsafe values', () => {
  for (const input of [
    '', '"title,unit,priceMinor,currency,stockQty"\na,b,1,YER,1',
    header, header + '\n"unfinished,b,1,YER,1', header + '\na,b,1,YER',
    header + '\na,b,1e3,YER,1', header + '\na,b,9007199254740992,YER,1',
    header + '\na,b,1,yEr,1', header + '\na,b,1,YER,2147483648',
    header + '\na,b,-1,YER,1', header + '\na,b,1,YER,1\n'.repeat(101),
    header + '\n' + 'a'.repeat(65536)
  ]) assert.throws(() => parseCatalogDocument(input));
});
