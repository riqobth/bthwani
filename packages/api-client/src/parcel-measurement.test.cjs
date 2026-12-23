const test=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {formatParcelWeight,parseParcelWeightInput}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/parcel-measurement.js'));

test('parcel weight labels retain exact grams across kilogram boundaries',()=>{
 for(const [grams,label] of [[1,'1 جم'],[999,'999 جم'],[1000,'1 كجم'],[1001,'1.001 كجم'],
  [1010,'1.01 كجم'],[1100,'1.1 كجم'],[2500,'2.5 كجم'],[499999,'499.999 كجم'],[500000,'500 كجم']])
  assert.equal(formatParcelWeight(grams),label);
});

test('parcel weight input accepts exact Arabic decimals and rejects invalid weights',()=>{
 for(const input of ['٢٫٥٠١','۲٫۵۰۱','2.501','2,501'])assert.equal(parseParcelWeightInput(input),2501);
 assert.equal(parseParcelWeightInput('٠٫٠٠١'),1);
 assert.equal(parseParcelWeightInput('٥٠٠'),500000);
 assert.equal(parseParcelWeightInput(' '),null);
 for(const input of ['0','500.001','1.0001','-1','1٫2٫3','1e2','999999999999999999999'])
  assert.equal(parseParcelWeightInput(input),'invalid');
});
