const test=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {parseCoordinatePairInput}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/coordinate-input.js'));

test('coordinate pairs accept Arabic decimals and preserve bounds and completeness',()=>{
 assert.deepEqual(parseCoordinatePairInput('١٥٫٣٥٤٧','٤٤٫٢٠٦٦'),{lat:15.3547,lng:44.2066});
 assert.deepEqual(parseCoordinatePairInput('-۹۰','۱۸۰'),{lat:-90,lng:180});
 assert.deepEqual(parseCoordinatePairInput('',''),{lat:null,lng:null});
 for(const pair of [['15',''],['91','0'],['0','181'],['1.12345678','0'],['1e2','0'],['--1','2']])
  assert.equal(parseCoordinatePairInput(...pair),'invalid');
});
