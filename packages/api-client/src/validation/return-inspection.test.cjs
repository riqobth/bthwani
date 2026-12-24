const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {validReturnInspectionInput:valid}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/validation/return-inspection.js'));
const measurement={kind:'mass',receivedBase:400};

test('accepts discrete and complete measured inspection commands',()=>{
 for(const input of [{action:'receive',quantity:1},{action:'inspect',condition:'damaged'},
  {action:'receive',measurement},{action:'inspect',condition:'apparently_intact',measurement}])assert.equal(valid(input),true);
});
test('rejects ambiguous or malformed physical proofs before sending',()=>{
 for(const input of [null,{},[],{action:'receive',quantity:1,measurement},{action:'receive',measurement:null},
  {action:'receive',measurement:{...measurement,kind:'piece'}},{action:'receive',measurement:{...measurement,receivedBase:0}},
  {action:'receive',measurement:{...measurement,receivedBase:1.5}},{action:'receive',measurement:{...measurement,receivedBase:2147483648}},
  {action:'receive',measurement:{...measurement,extra:1}},{action:'inspect',condition:'damaged',quantity:1},
  {action:'inspect',condition:'damaged',measurement,extra:1},{action:'inspect',condition:'refund',measurement},
  {action:'unknown',condition:'damaged'}])assert.equal(valid(input),false,JSON.stringify(input));
});
