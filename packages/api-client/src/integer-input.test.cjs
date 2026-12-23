const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {parseIntegerInput,parseHandoffProofInput,trimTrailingZeros}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));

test('trim only trailing zeroes from decimal fractions',()=>{
 for(const [input,expected] of [['',''],['000',''],['0100','01'],['1002','1002'],['1200','12']])
  assert.equal(trimTrailingZeros(input),expected);
});
test('wire integer separates empty from exact zero and rejects non-integer syntax',()=>{
 for(const s of ['', ' ', '1e3','0x10','1.5','-1','+1','Infinity','2147483648','9007199254740993'])
  assert.equal(parseIntegerInput(s,0,2147483647),null,s);
 for(const s of ['0','٠','۰',' 00 '])assert.equal(parseIntegerInput(s,0,2147483647),0,s);
 assert.equal(parseIntegerInput('١٢٣',1,2147483647),123);
 assert.equal(parseIntegerInput('۱۲۳',1,2147483647),123);
 assert.equal(parseIntegerInput('0',1,Number.MAX_SAFE_INTEGER),null);
 assert.equal(parseIntegerInput('2147483647',0,2147483647),2147483647);
});

test('positive money and identifier input preserves safe integer boundaries without rounding',()=>{
 for(const s of ['','0','-1','1.1','1.0','1e2','9007199254740992','9007199254740993','1,000','١٫٥'])
  assert.equal(parseIntegerInput(s,1,Number.MAX_SAFE_INTEGER),null,s);
 for(const s of ['9007199254740991','٩٠٠٧١٩٩٢٥٤٧٤٠٩٩١'])assert.equal(parseIntegerInput(s,1,Number.MAX_SAFE_INTEGER),Number.MAX_SAFE_INTEGER,s);
 assert.equal(parseIntegerInput('٢٥٠',1,Number.MAX_SAFE_INTEGER),250);
});

test('handoff input localizes only digits and hex case without changing proof length or dropping characters',()=>{
 for(const input of ['ab91300f','aB٩١۳۰۰f','AB۹۱۳٠٠F']){
  assert.equal(parseHandoffProofInput(input),'ab91300f',input);
 }
 for(const input of ['','ab91300','ab91300f ','ab91-00f','ab91\u200f00f','ag91300f','ａｂ91300f','ab91300ff']){
  assert.equal(parseHandoffProofInput(input),null,input);
 }
});
