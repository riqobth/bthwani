const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {searchSupportPage}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/support/support-page-search.js'));
test('filters only loaded cases by exact identifiers, subject and displayed state',()=>{
 const rows=[{id:12,orderId:34,subject:'تأخّر الطلب',state:'open'},{id:21,orderId:45,subject:'مشكلة الدفع',state:'resolved'}];
 assert.deepEqual(searchSupportPage(rows,'١٢'),[rows[0]]);
 assert.deepEqual(searchSupportPage(rows,'٤٥'),[rows[1]]);
 assert.deepEqual(searchSupportPage(rows,'تاخر مفتوحة'),[rows[0]]);
 assert.deepEqual(searchSupportPage(rows,'مشكلة محلولة'),[rows[1]]);
 assert.deepEqual(searchSupportPage(rows,'1e2'),[]);
 assert.deepEqual(searchSupportPage(rows,'ـَ'),[]);
 assert.equal(searchSupportPage(rows,' '),rows);
});
