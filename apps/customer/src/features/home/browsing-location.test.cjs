const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {serviceCities,visibleBrowsingLocation}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/customer/src/features/home/browsing-location.js'));

test('cities use stable active area identities and private selections require the same account',()=>{
 const areas=[{cityId:2,cityName:'عدن',serviceAreaId:7},{cityId:2,cityName:'عدن',serviceAreaId:8},
  {cityId:3,cityName:'صنعاء',serviceAreaId:9}];
 assert.deepEqual(serviceCities(areas),[{cityId:2,cityName:'عدن'},{cityId:3,cityName:'صنعاء'}]);
 assert.deepEqual(serviceCities([]),[]);
 const city={city:{cityId:2,cityName:'عدن'}};
 const privateAddress={area:areas[0],address:{id:4,label:'المنزل',scope:'account-a'}};
 assert.strictEqual(visibleBrowsingLocation(city,undefined),city);
 assert.strictEqual(visibleBrowsingLocation(privateAddress,'account-a'),privateAddress);
 assert.equal(visibleBrowsingLocation(privateAddress,'account-b'),null);
 assert.equal(visibleBrowsingLocation(privateAddress,undefined),null);
});
