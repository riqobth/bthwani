const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {validCustomerOrderSearch:valid}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'packages/api-client/src/validation/customer-order-search.js'));
test('customer search accepts Arabic text and digits within the request bounds',()=>{
 for(const value of ['أرز أبيض','خبز بُرّ','١٢','۱۲','a'.repeat(80)])assert.ok(valid(value));
 for(const value of ['',null,' query','query ','a'.repeat(81),'a\nb','1 2 3 4 5 6 7 8 9'])assert.ok(!valid(value));
});
