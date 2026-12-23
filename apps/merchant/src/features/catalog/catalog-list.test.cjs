const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {filterCatalog,catalogPage,catalogSearchText}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/merchant/src/features/catalog/catalog-list.js'));
const rows=Array.from({length:43},(_,i)=>({id:i+1,title:i===0?'خُبْز عربي':'صنف '+(i+1),unit:'رغيف',currency:'YER'}));
test('search matches Arabic marks and all terms without merging distinct letters',()=>{
 assert.equal(catalogSearchText(' خـبز '),'خبز');
 assert.equal(catalogSearchText(' خـ\u064Bبز '),'خبز');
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

test('ordering is deterministic and leaves source offers unchanged',()=>{
 const {orderCatalog}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/merchant/src/features/catalog/catalog-list.js'));
 const offers=[{id:3,title:'تمر',stockQty:2},{id:1,title:'خبز',stockQty:2},{id:2,title:'أرز',stockQty:0}];
 const original=structuredClone(offers);
 assert.deepEqual(orderCatalog(offers,'quantity').map(x=>x.id),[2,1,3]);
 assert.deepEqual(orderCatalog(offers,'name').map(x=>x.id),[2,3,1]);
 assert.deepEqual(orderCatalog(offers,'original'),original);
 assert.deepEqual(offers,original);
});

test('selected barcode result follows sorted pages after clearing search',()=>{
 const {orderCatalog}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/merchant/src/features/catalog/catalog-list.js'));
 const offers=rows.map(row=>({...row,stockQty:44-row.id}));
 const sorted=orderCatalog(offers,'quantity');
 const page=Math.floor(sorted.findIndex(row=>row.id===1)/20);
 assert.equal(page,2);
 assert.equal(catalogPage(sorted,page).items.at(-1).id,1);
});

test('stock review includes only active offers with low or empty stock',()=>{
 const {catalogNeedingStockReview}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/catalog/catalog-list.js'));
 const items=[{id:1,available:true,stockQty:0,stockAttention:'empty'},{id:2,available:true,stockQty:3,stockAttention:'low'},
  {id:3,available:true,stockQty:4},{id:4,available:false,stockQty:0}];
 assert.deepEqual(catalogNeedingStockReview(items).map(i=>i.id),[1,2]);
 assert.equal(items.length,4);
});

test('stock review separates owner-provided empty and low signals without changing offers',()=>{
 const {stockReviewCounts,catalogNeedingStockReview}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/merchant/src/features/catalog/catalog-list.js'));
 const rows=[{id:1,stockAttention:'low'},{id:2,stockAttention:'empty'},{id:3},{id:4,stockAttention:'low'}];
 assert.deepEqual(stockReviewCounts(rows),{empty:1,low:2});
 assert.deepEqual(catalogNeedingStockReview(rows,'empty').map(x=>x.id),[2]);
 assert.deepEqual(catalogNeedingStockReview(rows,'low').map(x=>x.id),[1,4]);
 assert.deepEqual(catalogNeedingStockReview(rows,'all').map(x=>x.id),[1,2,4]);
 assert.deepEqual(stockReviewCounts([]),{empty:0,low:0});
});
