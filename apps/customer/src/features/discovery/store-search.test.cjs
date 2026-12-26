const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { searchPublishedStores } = require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/customer/src/features/discovery/store-search.js'));

const rows = Object.freeze([
 Object.freeze({ categoryId: 1, id: 7, name: 'أفران الـيمن', city: 'صَنْعَاء', activity: 'مخبز', acceptingOrders: false }),
 Object.freeze({ categoryId: 2, id: 17, name: 'Aden Market', city: 'عدن', activity: 'بقالة', acceptingOrders: true }),
 Object.freeze({ categoryId: 2, id: 42, name: 'بقالة اليمن', city: 'صنعاء', activity: 'بقالة', acceptingOrders: true }),
]);

test('all terms must match the same published store across name, city or activity', () => {
 assert.deepEqual(searchPublishedStores(rows, '  صنعاء   افران مخبز  '), [rows[0]]);
 assert.deepEqual(searchPublishedStores(rows, 'اليَمَن صنعاء'), [rows[0], rows[2]]);
 assert.deepEqual(searchPublishedStores(rows, 'market عَدَن'), [rows[1]]);
 assert.deepEqual(searchPublishedStores(rows, 'صنعاء MARKET'), []);
 assert.equal(rows[0].name, 'أفران الـيمن');
});

test('store numbers match exactly and never add unpublished results', () => {
 for (const query of ['7', '٧', '۷']) assert.deepEqual(searchPublishedStores(rows, query), [rows[0]]);
 for (const query of ['1', '7e0', '٩٠٠٧١٩٩٢٥٤٧٤٠٩٩٢', 'ـَ', 'ـً']) assert.deepEqual(searchPublishedStores(rows, query), []);
 assert.deepEqual(searchPublishedStores([], '٧'), []);
 assert.strictEqual(searchPublishedStores(rows, '  '), rows);
});

test('service and order status constrain text and exact Store matches independently', () => {
 const area={cityId:1,countryCode:'YE',cityName:'عدن',serviceAreaId:5,serviceAreaName:'المعلا'};
 const stores = [
  {...rows[0], pickupEnabled:true, deliveryEnabled:false, scheduleEnabled:false, openNow:true, serviceAreas:[]},
  {...rows[1], pickupEnabled:false, deliveryEnabled:true, scheduleEnabled:true, openNow:false, serviceAreas:[area]},
  {...rows[2], pickupEnabled:true, deliveryEnabled:true, scheduleEnabled:true, openNow:true, serviceAreas:[]},
 ];
 assert.deepEqual(searchPublishedStores(stores,'',{method:'pickup'}),[stores[0],stores[2]]);
 assert.deepEqual(searchPublishedStores(stores,'عدن',{method:'delivery'}),[stores[1]]);
 assert.deepEqual(searchPublishedStores(stores,'٧',{acceptingNow:true}),[]);
 assert.deepEqual(searchPublishedStores(stores,'١٧',{method:'pickup'}),[]);
 assert.deepEqual(searchPublishedStores(stores,'١٧',{method:'delivery',acceptingNow:true}),[]);
 assert.deepEqual(searchPublishedStores(stores,'صنعاء',{method:'pickup',acceptingNow:true}),[stores[2]]);
 assert.deepEqual(searchPublishedStores(stores,'',{acceptingNow:true}),[stores[2]]);
 assert.deepEqual(searchPublishedStores(stores,'ـ',{method:'delivery'}),[]);
 assert.deepEqual(searchPublishedStores(stores,'',{serviceAreaId:5}),[stores[1]]);
 assert.deepEqual(searchPublishedStores(stores,'المعلا'),[stores[1]]);
 assert.deepEqual(searchPublishedStores(stores,'',{serviceAreaId:5,method:'pickup'}),[]);
});

test('configured delivery needs active coverage, while browsing and pickup remain independent', () => {
 const uncovered = {...rows[1], pickupEnabled:false, deliveryEnabled:true, serviceAreas:[]};
 const pickup = {...uncovered, id:18, pickupEnabled:true};
 const disabled = {...pickup, id:19, deliveryEnabled:false, serviceAreas:[{serviceAreaId:5,cityName:'عدن',serviceAreaName:'المعلا'}]};
 const stores = [uncovered,pickup,disabled];
 assert.deepEqual(searchPublishedStores(stores,'١٧'),[uncovered]);
 assert.deepEqual(searchPublishedStores(stores,'',{method:'delivery'}),[]);
 assert.deepEqual(searchPublishedStores(stores,'',{acceptingNow:true}),[pickup,disabled]);
 assert.deepEqual(searchPublishedStores(stores,'',{serviceAreaId:5}),[]);
 assert.deepEqual(searchPublishedStores(stores,'المعلا'),[]);
});

test('city browsing matches active delivery coverage across areas and combines with other filters',()=>{
 const a={cityId:1,serviceAreaId:5},b={cityId:1,serviceAreaId:6},c={cityId:2,serviceAreaId:7};
 const stores=[
  {id:1,deliveryEnabled:true,serviceAreas:[a],pickupEnabled:true},
  {id:2,deliveryEnabled:true,serviceAreas:[b,c],pickupEnabled:false},
  {id:3,deliveryEnabled:false,serviceAreas:[a],pickupEnabled:true},
  {id:4,deliveryEnabled:true,serviceAreas:[],pickupEnabled:true},
 ];
 assert.deepEqual(searchPublishedStores(stores,'',{cityId:1}),[stores[0],stores[1]]);
 assert.deepEqual(searchPublishedStores(stores,'',{cityId:2}),[stores[1]]);
 assert.deepEqual(searchPublishedStores(stores,'',{cityId:1,serviceAreaId:6}),[stores[1]]);
 assert.deepEqual(searchPublishedStores(stores,'',{cityId:1,method:'pickup'}),[stores[0]]);
 assert.deepEqual(searchPublishedStores(stores,'',{cityId:99}),[]);
});

test('platform category selection combines with search and resets without changing store data', () => {
 assert.deepEqual(searchPublishedStores(rows,'',{categoryId:2}),[rows[1],rows[2]]);
 assert.deepEqual(searchPublishedStores(rows,'عدن',{categoryId:2}),[rows[1]]);
 assert.deepEqual(searchPublishedStores(rows,'7',{categoryId:2}),[]);
 assert.strictEqual(searchPublishedStores(rows,'',{}),rows);
});

test('marketplace pages are stable, bounded and prioritize currently orderable stores',()=>{
 const {browsePublishedStores}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/customer/src/features/discovery/store-search.js'));
 const stores=Array.from({length:25},(_,i)=>({
  id:i+1,name:'متجر '+(i+1),acceptingOrders:i%2===0,pickupEnabled:true,scheduleEnabled:false,
 }));
 const copy=structuredClone(stores);
 const first=browsePublishedStores(stores,'available',0);
 assert.equal(first.count,25);
 assert.equal(first.pages,3);
 assert.ok(first.items.every(s=>s.acceptingOrders));
 assert.equal(browsePublishedStores(stores,'name',99).items.length,1);
 assert.equal(browsePublishedStores(stores,'original',-1).page,0);
 assert.deepEqual(browsePublishedStores([], 'name',3),{count:0,pages:1,page:0,items:[]});
 assert.deepEqual(stores,copy);
});

test('recent publication order preserves fractional precision, stable ties and unknown times',()=>{
 const {browsePublishedStores}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/customer/src/features/discovery/store-search.js'));
 const stores=[{id:1},{id:4,publishedAt:'2026-12-26T12:00:00Z'},
  {id:3,publishedAt:'2026-12-26T12:00:00.000002Z'},{id:2,publishedAt:'2026-12-26T12:00:00.000001Z'},
  {id:5,publishedAt:'2026-12-26T12:00:00.000002Z'}];
 assert.deepEqual(browsePublishedStores(stores,'recent',0).items.map(s=>s.id),[3,5,2,4,1]);
 assert.deepEqual(browsePublishedStores(stores,'original',0).items,stores);
});

test('search ranks exact store numbers and names before prefixes and other matches',()=>{
 const stores=[
  {id:90,name:'سوق عدن ٢',city:'عدن',activity:'بقالة'},
  {id:80,name:'عدن الكبير',city:'صنعاء',activity:'بقالة'},
  {id:70,name:'عَدَن',city:'صنعاء',activity:'مخبز'},
  {id:60,name:'سوق آخر',city:'عدن',activity:'بقالة'},
  {id:2,name:'فرع ٢',city:'صنعاء',activity:'مخبز'}
 ];
 assert.deepEqual(searchPublishedStores(stores,'عدن').map(s=>s.id),[70,80,90,60]);
 assert.deepEqual(searchPublishedStores(stores,'٢').map(s=>s.id),[2,90]);
 assert.deepEqual(searchPublishedStores(stores,'فرع 2').map(s=>s.id),[2]);
 assert.deepEqual(stores.map(s=>s.id),[90,80,70,60,2]);
});

test('nearby ordering uses the whole filtered list, stable ties and unknown locations last',()=>{
 const {browsePublishedStores}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/customer/src/features/discovery/store-search.js'));
 const {straightLineKm,addressOrigin,stillAuthorizedOrigin}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/customer/src/features/discovery/nearby-stores.js'));
 const point={latitude:15,longitude:44};
 assert.equal(straightLineKm(point,point),0);
 assert.ok(straightLineKm({latitude:0,longitude:179},{latitude:0,longitude:-179})<223);
 const stores=Array.from({length:15},(_,i)=>({id:i+1,...(i===14?{}:{discoveryLocation:{latitude:15,longitude:44+(14-i)*0.01}})}));
 const origin={scope:'a',label:'home',point};
 const first=browsePublishedStores(stores,'nearby',0,origin);
 assert.equal(first.items[0].id,14);
 assert.equal(browsePublishedStores(stores,'nearby',1,origin).items.at(-1).id,15);
 const address={id:4,revision:'2',label:'home',serviceAreaActive:true,...point};
 const privateOrigin=addressOrigin(address,'a');
 assert.ok(stillAuthorizedOrigin(privateOrigin,[address],'a'));
 assert.equal(stillAuthorizedOrigin(privateOrigin,[address],'b'),false);
 assert.equal(stillAuthorizedOrigin(privateOrigin,[{...address,revision:'3'}],'a'),false);
 assert.equal(addressOrigin({...address,latitude:null},'a'),null);
});
