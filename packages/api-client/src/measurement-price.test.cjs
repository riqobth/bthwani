const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {measuredPriceMinor}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/measurement-price.js'));
test('measured price uses exact minor units and rejects unsafe inputs',()=>{
 for(const [rate,quantity,expected] of [[1200,250,300],[0,250,0],[100,333,null],[Number.MAX_SAFE_INTEGER,1000,Number.MAX_SAFE_INTEGER],[Number.MAX_SAFE_INTEGER,1001,null],[-1,1000,null],[1,-1,null],[1.5,1000,null],[Infinity,1,null]]){
  assert.equal(measuredPriceMinor(rate,quantity),expected);
 }
});
