const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {sameCatalogAttempt,visibleCatalogAttempt,canRestoreCatalogAttempt,reconcileCreatedItem}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/catalog/catalog-attempt.js'));
const scope='a'.repeat(64),other='b'.repeat(64);
const input={requestId:'b3300000-0000-4000-8000-000000000001',title:'Bread',unit:'piece',priceMinor:100,currency:'YER',stockQty:0,available:true};
const a={kind:'private',scope,storeId:7,input};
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
 for(const v of [{...a,scope:other},{...a,storeId:8},{...a,input:{...input,stockQty:1}},{...a,input:{...input,requestId:'new'}}])assert.equal(sameCatalogAttempt(a,v),false);
 const shared={kind:'shared',scope,storeId:7,sourceItemId:9,input:{requestId:input.requestId,sourceRevision:'2',priceMinor:100,currency:'YER',available:false}};
 assert.ok(sameCatalogAttempt(shared,{...shared,input:{...shared.input}}));
 assert.equal(sameCatalogAttempt(shared,{...shared,sourceItemId:10}),false);
 assert.equal(sameCatalogAttempt(shared,{...shared,input:{...shared.input,sourceRevision:'3'}}),false);
 assert.equal(sameCatalogAttempt(a,shared),false);
});

test('confirmed replay preserves the existing row and list identity if unchanged',()=>{
 const first={id:1,storeId:7,title:'a',unit:'piece',priceMinor:100,currency:'YER',stockQty:0,available:true,revision:'1'};
 const second={...first,id:2,title:'b'};
 const rows=[first,second];
 assert.equal(reconcileCreatedItem(rows,{...first}),rows);
 const changed={...first,revision:'2',stockQty:3};
 assert.deepEqual(reconcileCreatedItem(rows,changed),[changed,second]);
 assert.deepEqual(reconcileCreatedItem(rows,{...first,id:3}),[first,second,{...first,id:3}]);
});
