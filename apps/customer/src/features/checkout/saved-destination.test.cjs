const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {savedDestinationAvailable}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/customer/src/features/checkout/saved-destination.js'));

test('saved checkout destination must still belong to the current address list',()=>{
 const selected={id:7,serviceAreaId:3,serviceAreaActive:true,address:'شارع 1',recipientName:'سارة',latitude:15,longitude:44};
 assert.equal(savedDestinationAvailable(selected,[selected]),true);
 assert.equal(savedDestinationAvailable(selected,[{...selected,label:'العمل',isDefault:true}]),true);
 assert.equal(savedDestinationAvailable(selected,[]),false);
 for(const change of [{id:8},{serviceAreaActive:false},{serviceAreaId:4},{address:'شارع 2'},
  {recipientName:'أحمد'},{latitude:16},{longitude:null}]){
  assert.equal(savedDestinationAvailable(selected,[{...selected,...change}]),false,JSON.stringify(change));
 }
 assert.equal(savedDestinationAvailable({...selected,latitude:undefined,longitude:undefined},
  [{...selected,latitude:null,longitude:null}]),true);
});
