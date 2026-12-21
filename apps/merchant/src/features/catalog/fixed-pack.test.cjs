const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {fixedPack,measurementBase,measurementInput}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/catalog/fixed-pack.js'));
test('standard units convert exactly to base units and back without rounding',()=>{
 assert.deepEqual(fixedPack('mass','٠٫٢٥','٢','١٢٠٠','standard'),
  {ok:true,pack:{unit:'عبوة 250 غ',stockQty:8,priceMinor:300}});
 assert.deepEqual(fixedPack('volume','0.5','1.5','250','standard'),
  {ok:true,pack:{unit:'عبوة 500 مل',stockQty:3,priceMinor:125}});
 assert.deepEqual(fixedPack('length','٠٫٥','٣','٢٠٠','standard'),
  {ok:true,pack:{unit:'عبوة 500 مم',stockQty:6,priceMinor:100}});
 assert.deepEqual(fixedPack('length','500','3001','200'),{ok:false,reason:'stock_remainder'});
 for(const base of [0,1,10,250,999,1000,1234567,Number.MAX_SAFE_INTEGER]){
  assert.equal(measurementBase(measurementInput(base,'standard'),'standard'),base);
  assert.equal(measurementBase(measurementInput(base,'base'),'base'),base);
 }
 for(const raw of ['','-1','1e3','1.0001','1,5','9007199254741'])assert.equal(measurementBase(raw,'standard'),null);
 assert.deepEqual(fixedPack('mass','0.333','0.999','100','standard'),{ok:false,reason:'price_remainder'});
});
test('exact mass and volume fixed packs accept Arabic digits and zero',()=>{
 assert.deepEqual(fixedPack('mass','٢٥٠','٢٠٠٠','١٢٠٠'),{ok:true,pack:{unit:'عبوة 250 غ',stockQty:8,priceMinor:300}});
 assert.deepEqual(fixedPack('volume','500','1500','250'),{ok:true,pack:{unit:'عبوة 500 مل',stockQty:3,priceMinor:125}});
 assert.deepEqual(fixedPack('mass','1000','0','0'),{ok:true,pack:{unit:'عبوة 1000 غ',stockQty:0,priceMinor:0}});
});
test('reject invalid, leftover stock and fractional atomic pack price',()=>{
 for(const value of ['','0','-1','1.5','1e3','9007199254740992'])assert.deepEqual(fixedPack('mass',value,'1000','1000'),{ok:false,reason:'invalid'});
 assert.deepEqual(fixedPack('mass','250','1001','1000'),{ok:false,reason:'stock_remainder'});
 assert.deepEqual(fixedPack('volume','333','999','1000'),{ok:true,pack:{unit:'عبوة 333 مل',stockQty:3,priceMinor:333}});
 assert.deepEqual(fixedPack('volume','333','999','100'),{ok:false,reason:'price_remainder'});
});
test('reject overflow without losing precision in intermediate products',()=>{
 assert.deepEqual(fixedPack('mass','1','2147483648','1000'),{ok:false,reason:'range'});
 assert.deepEqual(fixedPack('mass','2000','2000','9007199254740990'),{ok:false,reason:'range'});
 assert.deepEqual(fixedPack('mass','1000','1000','9007199254740991'),{ok:true,pack:{unit:'عبوة 1000 غ',stockQty:1,priceMinor:9007199254740991}});
});
