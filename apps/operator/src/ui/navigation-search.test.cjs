const {test}=require('node:test');
const assert=require('node:assert/strict');

const {join}=require('node:path');
const {matchesOperatorSearch}=require(join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/operator/src/ui/navigation-search.js'));
test('search handles Arabic variants and multiple fields without matching blank input',()=>{
 assert.ok(matchesOperatorSearch('ادارة التجار',['إدارة التجار']));
 assert.ok(matchesOperatorSearch('عدن 12',['متجر عدن',12]));
 assert.ok(matchesOperatorSearch('عدن ١۲',['متجر عدن',12]));
 assert.equal(matchesOperatorSearch('۱٣',[12]),false);
 assert.equal(matchesOperatorSearch('ـَ',['متجر']),false);
 assert.ok(matchesOperatorSearch('متجر',['مـ\u064Bتجر']));
});
