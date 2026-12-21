const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {sameCatalogAttempt,visibleCatalogAttempt,canRestoreCatalogAttempt}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/catalog/catalog-attempt.js'));
const scope='a'.repeat(64),other='b'.repeat(64);
const input={requestId:'b3300000-0000-4000-8000-000000000001',sourceRevision:'2',priceMinor:100,currency:'YER',available:false};
const a={kind:'shared',scope,storeId:7,sourceItemId:9,input};
test('restore a pending catalogue command only for verified same account and Store',()=>{
 assert.equal(visibleCatalogAttempt(a,scope,7),a);
 for(const [s,id] of [[other,7],[scope,8],[undefined,7],[scope,undefined]])assert.equal(visibleCatalogAttempt(a,s,id),null);
 assert.ok(canRestoreCatalogAttempt(a,scope,[{id:7}]));
 assert.equal(canRestoreCatalogAttempt(a,other,[{id:7}]),false);
 assert.equal(canRestoreCatalogAttempt(a,scope,[{id:8}]),false);
 assert.equal(canRestoreCatalogAttempt(a,undefined,[{id:7}]),false);
});
test('one exact unresolved attempt cannot be replaced by a new or altered command',()=>{
 assert.ok(sameCatalogAttempt(a,{...a,input:{...input}}));
 for(const v of [{...a,scope:other},{...a,storeId:8},{...a,input:{...input,priceMinor:101}},{...a,input:{...input,requestId:'new'}}])assert.equal(sameCatalogAttempt(a,v),false);

});
