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
