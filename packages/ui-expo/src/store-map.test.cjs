const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {pathToFileURL}=require('node:url');

test('map links use only the published point or the public address',async()=>{
 const {storeMapUrl}=await import(pathToFileURL(path.join(__dirname,'store-map.ts')).href);
 const store={address:'شارع A & B',city:'عدن',discoveryLocation:{latitude:15.3,longitude:44.2}};
 const point=new URL(storeMapUrl(store));
 assert.equal(point.origin,'https://www.google.com');
 assert.equal(point.pathname,'/maps/search/');
 assert.equal(point.searchParams.get('api'),'1');
 assert.equal(point.searchParams.get('query'),'15.3,44.2');
 const address=new URL(storeMapUrl({...store,discoveryLocation:undefined}));
 assert.equal(address.searchParams.get('query'),'شارع A & B، عدن');
});
