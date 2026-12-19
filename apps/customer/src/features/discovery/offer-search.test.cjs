const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {searchStoreOffers}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/discovery/offer-search.js'));

const offers=[
 {id:12,title:'خبز بُرّ',unit:'رغيف',stockQty:4},
 {id:13,title:'أرز أبيض',unit:'كيلو',stockQty:0}
];
test('offer search follows Arabic normalization and matches units and IDs',()=>{
 assert.deepEqual(searchStoreOffers(offers,'ارز ابيض'),[offers[1]]);
 assert.deepEqual(searchStoreOffers(offers,'خبز رغيف'),[offers[0]]);
 assert.deepEqual(searchStoreOffers(offers,'١٢'),[offers[0]]);
 assert.deepEqual(searchStoreOffers(offers,'ـ'),[]);
 assert.deepEqual(searchStoreOffers(offers,'غير موجود'),[]);
});
test('search does not mutate or remove unselected offers',()=>{
 const snapshot=JSON.stringify(offers);
 assert.deepEqual(searchStoreOffers(offers,'كيلو'),[offers[1]]);
 assert.equal(JSON.stringify(offers),snapshot);
 assert.equal(searchStoreOffers(offers,'  '),offers);
});

test('browsing orders within currencies, pages and preserves original offers',()=>{
 const {browseStoreOffers}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/discovery/offer-search.js'));
 const rows=Array.from({length:50},(_,i)=>({id:i+1,title:'صنف '+(i+1),unit:'قطعة',currency:i%2?'YER':'USD',priceMinor:50-i}));
 const original=structuredClone(rows);
 const first=browseStoreOffers(rows,'','price',0);
 assert.equal(first.pages,3);
 assert.equal(first.items.length,24);
 assert.ok(first.items.every(x=>x.currency==='USD'));
 assert.equal(first.items[0].priceMinor,2);
 assert.equal(browseStoreOffers(rows,'','price',99).items.length,2);
 assert.equal(browseStoreOffers(rows,'صنف 1','name',99).page,0);
 assert.deepEqual(rows,original);
});
