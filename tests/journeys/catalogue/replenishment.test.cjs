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
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const load=p=>import(pathToFileURL(path.join(root,p)).href);
const base={storeId:1,itemId:2,stockId:'10000000-0000-4000-8000-000000000001',unit:'قطعة',
 historyDays:28,unitEpoch:'0',available:'3',consumed:'29',incoming:'7',unverifiedOrders:'0'};
test('estimate uses exact ceiling, reviewed incoming and available stock',async()=>{
 const {replenishmentEstimate:f}=await load('apps/merchant/src/features/inventory/replenishment.ts');
 assert.deepEqual(f(base,'٠','٢٨','٢'),{kind:'estimate',demand:29n,suggested:24n,canPrefill:true});
 assert.deepEqual(f(base,'1','1','0'),{kind:'estimate',demand:3n,suggested:0n,canPrefill:false});
 assert.deepEqual(f({...base,historyDays:1,consumed:'2147483648',available:'0'},'0','1','0'),
  {kind:'estimate',demand:2147483648n,suggested:2147483648n,canPrefill:false});
 assert.deepEqual(f(base,'0','28','7'),{kind:'estimate',demand:29n,suggested:19n,canPrefill:true});
 assert.deepEqual(f({...base,historyDays:1,consumed:'2147483647',available:'0'},'0','1','0'),
  {kind:'estimate',demand:2147483647n,suggested:2147483647n,canPrefill:true});
 const huge=f({...base,historyDays:1,consumed:'999999999999999999999999999999',available:'0'},'365','365','0');
 assert.equal(huge.demand,999999999999999999999999999999n*730n);
 assert.equal(huge.canPrefill,false);
});
test('missing history and invalid inputs cannot prefill',async()=>{
 const {replenishmentEstimate:f}=await load('apps/merchant/src/features/inventory/replenishment.ts');
 assert.deepEqual(f({...base,historyDays:0},'1','1','0'),{kind:'no-history'});
 for(const args of [['','1','0'],['366','1','0'],['0','0','0'],['0','366','0'],['1','1','8'],
  ['1','1','-1'],['1e2','1','0'],['1','1',''],['1','1','1.1']]) {
  const result=f(base,...args);
  assert.equal(result.kind,'invalid');
  assert.deepEqual(result,{kind:'invalid'});
 }
 assert.deepEqual(f({...base,consumed:'0'},'0','1','0'),{kind:'estimate',demand:0n,suggested:0n,canPrefill:false});
});
test('evidence rejects malformed quantities, scopes and periods',async()=>{
 const {parseReplenishmentEvidence:parse}=await load('packages/api-client/src/validation/replenishment.ts');
 assert.deepEqual(parse(base),base);
 for(const patch of [{available:'-1'},{consumed:'01'},{incoming:4},{unitEpoch:'-1'},{historyDays:29},{historyDays:-1},
  {stockId:'00000000-0000-0000-0000-000000000000'},{storeId:0},{unit:''},{extra:true}]){
  assert.throws(()=>parse({...base,...patch}));
 }
});
