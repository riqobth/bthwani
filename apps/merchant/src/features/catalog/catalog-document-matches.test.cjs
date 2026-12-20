const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {catalogDocumentMatches}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/merchant/src/features/catalog/catalog-document-matches.js'));

test('suggests same title and unit within the authorized Store and document',()=>{
 const rows=[{line:2,title:' خبز  عربي ',unit:'رغيف'},{line:3,title:'خبز عربي',unit:'رغيف'},
  {line:4,title:'خبز عربي',unit:'كرتون'},{line:5,title:'حليب',unit:'لتر'}];
 const items=[{id:7,title:'خبز عربي',unit:'رغيف'},{id:8,title:'خبز عربي',unit:'رغيف'},
  {id:9,title:'خبز عربي',unit:'كرتون'}];
 const matches=catalogDocumentMatches(rows,items);
 assert.deepEqual(matches.get(2),{offerIds:[7,8],otherLines:[3]});
 assert.deepEqual(matches.get(3),{offerIds:[7,8],otherLines:[2]});
 assert.deepEqual(matches.get(4),{offerIds:[9],otherLines:[]});
 assert.deepEqual(matches.get(5),{offerIds:[],otherLines:[]});
});
