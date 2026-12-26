const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {parseOffer}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'packages/api-client/src/validation/catalog.js'));

test('public offer options survive validation with and without pickup stock',()=>{
 const offer={id:2,storeId:1,title:'حليب · لتر',unit:'عبوة',priceMinor:300,currency:'YER',stockQty:10};
 for(const value of [offer,{...offer,centralStockQty:10,pickupStock:[]}]){
  assert.deepEqual(parseOffer({...value,hasOptions:true}),{...value,hasOptions:true});
  assert.deepEqual(parseOffer({...value,productTitle:'حليب',optionLabel:'لتر'}),{...value,productTitle:'حليب',optionLabel:'لتر'});
  assert.throws(()=>parseOffer({...value,optionLabel:'لتر'}));
  assert.throws(()=>parseOffer({...value,productTitle:'حليب',optionLabel:null}));
  assert.deepEqual(parseOffer(value),value);
  for(const invalid of [null,'true',1,{},[]])
   assert.throws(()=>parseOffer({...value,hasOptions:invalid}));
  assert.throws(()=>parseOffer({...value,hasOptions:true,unknown:true}));
 }
});
