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

test('category browsing uses the platform tree and includes descendants',()=>{
 const {storeProductCategories,filterProductCategory}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/discovery/offer-search.js'));
 const category={id:7,nameAr:'ألبان',nameEn:'Dairy',aliases:['حليب'],parentId:null,sortOrder:2,icon:'grid'};
 const child={id:8,nameAr:'حليب طازج',nameEn:'Milk',aliases:[],parentId:7,sortOrder:0,icon:'droplet'};
 const rows=[{...offers[0],category},{...offers[1],category},{id:14,title:'خبز',unit:'قطعة'}];
 assert.deepEqual(storeProductCategories(rows,[category,child]).map(r=>r.category),[category]);
 assert.deepEqual(filterProductCategory([{...rows[0],category:child}],7,[category,child]),[{...rows[0],category:child}]);
 assert.deepEqual(filterProductCategory(rows,7),rows.slice(0,2));
 assert.deepEqual(filterProductCategory(rows,0),[]);
 assert.equal(filterProductCategory(rows,null),rows);
 assert.deepEqual(searchStoreOffers(rows,'البان'),rows.slice(0,2));
 assert.deepEqual(searchStoreOffers(rows,'حليب'),rows.slice(0,2));
 assert.deepEqual(searchStoreOffers(rows,'dairy'),rows.slice(0,2));
 assert.deepEqual(filterProductCategory(rows,99),[]);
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

test('comparison ordering groups compatible units and currencies and places unknown prices last',()=>{
 const {browseStoreOffers}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/discovery/offer-search.js'));
 const rows=[
  {id:1,currency:'YER',priceMinor:10},
  {id:2,currency:'YER',priceMinor:100,comparisonPrice:{kind:'mass',priceMinor:500}},
  {id:3,currency:'YER',priceMinor:200,comparisonPrice:{kind:'mass',priceMinor:400}},
  {id:4,currency:'YER',priceMinor:0,comparisonPrice:{kind:'volume',priceMinor:0}},
  {id:5,currency:'USD',priceMinor:1,comparisonPrice:{kind:'mass',priceMinor:1000}},
  {id:6,currency:'YER',priceMinor:200,comparisonPrice:{kind:'mass',priceMinor:400}}
 ];
 assert.deepEqual(browseStoreOffers(rows,'','comparison',0).items.map(x=>x.id),[5,3,6,2,4,1]);
 assert.deepEqual(rows.map(x=>x.id),[1,2,3,4,5,6]);
});
