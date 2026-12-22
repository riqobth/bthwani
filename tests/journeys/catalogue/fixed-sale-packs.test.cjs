const {test}=require('node:test');
const assert=require('node:assert/strict');
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
const root=path.resolve(__dirname,'../../..');
registerHooks({resolve(specifier,context,next){
 if(specifier==='@bthwani/api-client')return next(pathToFileURL(path.join(root,'packages/api-client/src/validation/integer-input.ts')).href,context);
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
test('fixed packs preserve exact base quantities and minor prices',async()=>{
 const {fixedPack,measurementBase,measurementInput}=await import(pathToFileURL(path.join(root,'apps/merchant/src/features/catalog/fixed-pack.ts')).href);
 for(const kind of ['mass','volume','length']){
  const suffix={mass:'غ',volume:'مل',length:'مم'}[kind];
  for(const size of [1,10,125,250,333,500,1000,1500]){
   for(const rate of [0,1,10,100,500,1000,1200,9007199254740991]){
    const result=fixedPack(kind,String(size),String(size*7),String(rate));
    const price=BigInt(size)*BigInt(rate);
    if(price%1000n)assert.deepEqual(result,{ok:false,reason:'price_remainder'});
    else if(price/1000n>9007199254740991n)assert.deepEqual(result,{ok:false,reason:'range'});
    else assert.deepEqual(result,{ok:true,pack:{unit:`عبوة ${size} ${suffix}`,stockQty:7,priceMinor:Number(price/1000n)}});
   }
   assert.deepEqual(fixedPack(kind,String(size),String(size*7+1),'1000'),
    size===1?{ok:true,pack:{unit:`عبوة 1 ${suffix}`,stockQty:8,priceMinor:1}}:{ok:false,reason:'stock_remainder'});
  }
 }
 for(const n of [0,1,999,1000,1234567,Number.MAX_SAFE_INTEGER]){
  assert.equal(measurementBase(measurementInput(n,'standard'),'standard'),n);
 }
 assert.deepEqual(fixedPack('mass','1','2147483648','1000'),{ok:false,reason:'range'});
 assert.deepEqual(fixedPack('mass','0','0','0'),{ok:false,reason:'invalid'});
});
