const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {locationCityMismatch}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/ui-expo/src/features/address-location/format.js'));

test('only known different cities warn before applying a location suggestion',()=>{
 assert.equal(locationCityMismatch('صنعاء','صَنْعَاء'),false);
 assert.equal(locationCityMismatch('صنعاء','عدن'),true);
 assert.equal(locationCityMismatch(' Aden ','aden'),false);
 assert.equal(locationCityMismatch('عدن',null),false);
 assert.equal(locationCityMismatch(undefined,'عدن'),false);
});
