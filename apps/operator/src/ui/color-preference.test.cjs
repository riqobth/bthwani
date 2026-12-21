const {test}=require('node:test');
const assert=require('node:assert/strict');
const {parseColorPreference,resolveColorMode}=require('./color-preference.ts');
test('personal appearance honors explicit selection and follows the system by default',()=>{
 for(const value of [undefined,null,'','invalid',{},'system'])assert.equal(parseColorPreference(value),'system');
 for(const dark of [true,false]){
  assert.equal(resolveColorMode('system',dark),dark?'dark':'light');
  for(const choice of ['light','dark']){
   assert.equal(parseColorPreference(choice),choice);
   assert.equal(resolveColorMode(choice,dark),choice);
  }
 }
});
