const test=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {canonicalGtin}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/validation/gtin.js'));
test('barcode normalization preserves identity and validates checksums',()=>{
 assert.equal(canonicalGtin('٠٠٠٠٠٠٠٠٠٠٠٠١٧'),'00000000000017');
 assert.equal(canonicalGtin('00000017'),'00000000000017');
 assert.equal(canonicalGtin('00000000000018'),null);
 assert.equal(canonicalGtin('00000000000000'),null);
 assert.equal(canonicalGtin('12x'),null);
});
