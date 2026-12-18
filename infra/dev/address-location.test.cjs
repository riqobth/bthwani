const {test}=require('node:test');
const assert=require('node:assert/strict');
const {streetSuggestion}=require('../../packages/ui-expo/src/features/address-location/format.ts');

test('suggestions require a street and preserve editable address components',()=>{
 assert.equal(streetSuggestion({street:' شارع النور ',streetNumber:'12',district:'عدن'}),'شارع النور، 12، عدن');
 assert.equal(streetSuggestion({street:'Main',district:'Main'}),'Main');
 assert.equal(streetSuggestion({street:null,district:'Aden'}),null);
 assert.equal(streetSuggestion({street:'A\nB'}),null);
 assert.equal(streetSuggestion({street:'x'.repeat(241)}),null);
});
