const {test}=require('node:test');
const assert=require('node:assert/strict');

const {matchesOperatorSearch}=require('./navigation-search.ts');
test('search handles Arabic variants and multiple fields without matching blank input',()=>{
 assert.ok(matchesOperatorSearch('ادارة التجار',['إدارة التجار']));
 assert.ok(matchesOperatorSearch('عدن 12',['متجر عدن',12]));
 assert.equal(matchesOperatorSearch('ـَ',['متجر']),false);
 assert.ok(matchesOperatorSearch('متجر',['مـ\u064Bتجر']));
});
