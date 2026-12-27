const {test}=require('node:test');
const assert=require('node:assert/strict');
const {createHash}=require('node:crypto');
const Module=require('node:module');
const path=require('node:path');
const fs=require('node:fs');

const originalLoad=Module._load;
let fingerprints;
try{
 Module._load=function(request,...args){
  if(request==='expo-crypto')return {
   CryptoDigestAlgorithm:{SHA256:'sha256'},
   digestStringAsync:async(algorithm,value)=>createHash(algorithm).update(value).digest('hex'),
  };
  return originalLoad.call(this,request,...args);
 };
 if(process.env.BTHWANI_CLIENT_TEST_OUTPUT){
  fingerprints=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
   'apps/customer/src/features/shopping/shopping-fingerprint.js'));
 }else{
  const ts=require('typescript-legacy');
  const filename=path.join(__dirname,'shopping-fingerprint.ts');
  const js=ts.transpileModule(fs.readFileSync(filename,'utf8'),{
   compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022},
  }).outputText;
  const compiled=new Module(filename,module);
  compiled.filename=filename;
  compiled.paths=module.paths;
  compiled._compile(js,filename);
  fingerprints=compiled.exports;
 }
}finally{Module._load=originalLoad}

test('a shopping retry binds the site and destination to the original command',async()=>{
 const args=['b0000000-0000-4000-8000-000000000001','https://shop.example/item','blue',2];
 const destination={kind:'saved',addressId:1,addressRevision:'2'};
 const first=await fingerprints.shoppingSiteFingerprint(...args,destination,1);
 assert.equal(await fingerprints.shoppingSiteFingerprint(...args,destination,1),first);
 assert.notEqual(await fingerprints.shoppingSiteFingerprint(...args,destination,2),first);
 assert.notEqual(await fingerprints.shoppingSiteFingerprint(...args,{...destination,addressRevision:'3'},1),first);
 assert.notEqual(await fingerprints.shoppingDestinationFingerprint(...args,destination),first);
});
