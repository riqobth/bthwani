const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {formatMoney,parseMoneyInput,moneyInputText}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/money-display.js'));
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

test('parses exact localized currency amounts without rounding',()=>{
 assert.equal(parseMoneyInput('١٢٫٣٤','YER'),1234);
 assert.equal(parseMoneyInput('۱۲.۳','USD'),1230);
 assert.equal(parseMoneyInput('12','JPY'),12);
 assert.equal(parseMoneyInput('1.234','KWD'),1234);
 assert.equal(parseMoneyInput('0','YER'),0);
 for(const value of ['', '-1','1e3','1,000','1.234','90071992547410'])
  assert.equal(parseMoneyInput(value,'YER'),null,value);
 assert.equal(parseMoneyInput('12','ZZZ'),null);
 assert.equal(parseMoneyInput('1.1','JPY'),null);
});
test('editable currency amounts round trip without grouping or rounding',()=>{
 for(const [amount,currency,text] of [[0,'YER','0.00'],[1234,'KWD','1.234'],[12,'JPY','12'],
  [Number.MAX_SAFE_INTEGER,'USD','90071992547409.91']]){
  assert.equal(moneyInputText(amount,currency),text);
  assert.equal(parseMoneyInput(text,currency),amount);
 }
 for(const [amount,currency] of [[-1,'USD'],[1.5,'USD'],[1,'ZZZ'],[Infinity,'USD']])
  assert.equal(moneyInputText(amount,currency),null);
});
