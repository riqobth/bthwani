const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {formatMoney}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/money-display.js'));
test('formats minor units using currency precision without rounding',()=>{
 assert.equal(formatMoney(12345,'USD'),'123.45 USD');
 assert.equal(formatMoney(250,'YER'),'2.50 YER');
 assert.equal(formatMoney(123,'JPY'),'123 JPY');
 assert.equal(formatMoney(1234,'KWD'),'1.234 KWD');
 assert.equal(formatMoney(-1,'USD'),'-0.01 USD');
 assert.equal(formatMoney(9007199254740991,'USD'),'90,071,992,547,409.91 USD');
 assert.equal(formatMoney(0,'USD'),'0.00 USD');
});
test('unknown currencies are explicitly shown in minor units and unsafe numbers are rejected',()=>{
 assert.match(formatMoney(123,'ZZZ'),/123 ZZZ.*وحدة صغرى/);
 assert.equal(formatMoney(Number.MAX_SAFE_INTEGER+1,'USD'),'—');
});
