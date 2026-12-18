const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {filterCatalog,catalogPage,catalogSearchText}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/merchant/src/features/catalog/catalog-list.js'));
const rows=Array.from({length:43},(_,i)=>({id:i+1,title:i===0?'خُبْز عربي':'صنف '+(i+1),unit:'رغيف',currency:'YER'}));
test('search matches Arabic marks and all terms without merging distinct letters',()=>{
 assert.equal(catalogSearchText(' خـبز '),'خبز');
 assert.deepEqual(filterCatalog(rows,'خبز YER'),[rows[0]]);
 assert.equal(filterCatalog(rows,'رغيف yer').length,43);
 assert.equal(filterCatalog(rows,'خبز USD').length,0);
 assert.notEqual(catalogSearchText('أ'),catalogSearchText('ا'));
});
test('pages clamp after filtering and keep active editors reachable',()=>{
 assert.equal(catalogPage(rows,0).items.length,20);
 assert.deepEqual(catalogPage(rows,9).items,rows.slice(40));
 assert.equal(catalogPage(rows,0,22).index,1);
 assert.equal(catalogPage([],2).index,0);
 assert.equal(catalogPage(rows.slice(0,2),2).index,0);
});
