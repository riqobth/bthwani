const {test}=require('node:test');
const assert=require('node:assert/strict');
// Register the component checks in the same client test suite.
require('./EnterpriseCreateForm.checks.cjs');
require('./EnterpriseRequestDetail.checks.cjs');
const fs=require('node:fs');
const path=require('node:path');
const Module=require('node:module');
const ts=Module.createRequire(path.resolve(__dirname,'../../../../../package.json'))('typescript-legacy');
function load(file,mocks={}){
 const filename=path.resolve(__dirname,file),mod=new Module(filename,module);
 mod.filename=filename;
 mod.require=id=>mocks[id]??require(id);
 mod._compile(ts.transpileModule(fs.readFileSync(filename,'utf8'),{
  compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022},
 }).outputText,filename);
 return mod.exports;
}
const root=path.resolve(__dirname,'../../../../..');
const coordinates=load(path.join(root,'packages/api-client/src/coordinate-input.ts'));
const primitives=load(path.join(root,'packages/api-client/src/validation/primitives.ts'),{
 '../service-error':{ServiceError:Error},
});
const {validServiceText,serviceLocations,serviceQuoteExpired,serviceQuoteAccepted}=load('enterprise-request-state.ts',{
 '@bthwani/api-client':{...coordinates,...primitives},
});
test('service details reject control characters, incomplete pins and invalid coordinates',()=>{
 assert.equal(validServiceText('طلب خاص',1000),true);
 assert.equal(validServiceText('طلب\nخاص',1000),false);
 assert.equal(validServiceText(' نص',1000),false);
 assert.equal(validServiceText('😀'.repeat(1001),1000),false);
 assert.deepEqual(serviceLocations(false,'','','','','',''),{});
 assert.equal(serviceLocations(true,'','','','','',''),null);
 assert.equal(serviceLocations(false,'صنعاء','15','','عدن','12','45'),null);
 assert.equal(serviceLocations(true,'صنعاء','91','44','عدن','12','45'),null);
 assert.deepEqual(serviceLocations(true,' صنعاء ','١٥٫٣','٤٤٫٢','عدن','12','45'),{
  pickupAddress:'صنعاء',pickupLatitude:15.3,pickupLongitude:44.2,
  dropoffAddress:'عدن',dropoffLatitude:12,dropoffLongitude:45,
 });
});
test('quote expiry is inclusive and rejects invalid dates',()=>{
 assert.equal(serviceQuoteExpired('2026-01-01T00:00:00Z',Date.parse('2026-01-01T00:00:00Z')),true);
 assert.equal(serviceQuoteExpired('bad',0),true);
 assert.equal(serviceQuoteExpired('2026-01-01T00:00:00Z',0),false);
});

test('quote acceptance recovery recognizes only the original commitment after progress',()=>{
 for(const status of ['accepted','in_progress','completed']){
  assert.equal(serviceQuoteAccepted({status,acceptedQuoteRevision:4},4),true);
  assert.equal(serviceQuoteAccepted({status,acceptedQuoteRevision:4},5),false);
 }
 for(const status of ['requested','quoted','cancelled'])
  assert.equal(serviceQuoteAccepted({status,acceptedQuoteRevision:4},4),false);
});

test('checkpoints isolate people and preserve only opaque create and upload metadata',()=>{
 const values=new Map();
 globalThis.localStorage={
  get length(){return values.size},key(i){return [...values.keys()][i]??null},
  getItem(k){return values.get(k)??null},setItem(k,v){values.set(k,v)},removeItem(k){values.delete(k)},
 };
 const checkpoint=load('enterprise-request-checkpoint.ts',{
  'react-native':{Platform:{OS:'web'}},'expo-secure-store':{},'@bthwani/api-client':primitives,
 });
 const scope='a'.repeat(64),fingerprint='f'.repeat(64),id='10000000-0000-4000-8000-000000000001';
 const uploadId='10000000-0000-4000-8000-000000000002';
 checkpoint.saveEnterpriseCheckpoint(scope,2,{requestId:id,fingerprint,description:'private'});
 checkpoint.saveEnterpriseUpload(scope,2,{requestId:uploadId,fingerprint,id:9,revision:1,kind:'manifest',base64:'private'});
 assert.deepEqual(checkpoint.readEnterpriseCheckpoint(scope,2),{requestId:id,fingerprint});
 assert.equal(checkpoint.readEnterpriseCheckpoint(scope,3),undefined);
 assert.equal(checkpoint.readEnterpriseUpload(scope,3),undefined);
 assert.deepEqual(checkpoint.readEnterpriseUpload(scope,2),{requestId:uploadId,fingerprint,id:9,revision:1,kind:'manifest'});
 assert.ok([...values.values()].every(value=>!value.includes('private')));
 assert.throws(()=>checkpoint.saveEnterpriseCheckpoint('invalid',2,{requestId:id,fingerprint}));
 assert.throws(()=>checkpoint.saveEnterpriseCheckpoint(scope,2,{requestId:id,fingerprint:'e'.repeat(64)}));
 assert.throws(()=>checkpoint.saveEnterpriseUpload(scope,2,{requestId:'invalid',fingerprint,id:9,revision:1,kind:'manifest'}));
 assert.throws(()=>checkpoint.saveEnterpriseUpload(scope,2,{requestId:uploadId,fingerprint:'e'.repeat(64),id:9,revision:1,kind:'manifest'}));
 checkpoint.clearEnterpriseCheckpoint(scope,2,id);
 assert.equal(checkpoint.readEnterpriseCheckpoint(scope,2),undefined);
 assert.ok(checkpoint.readEnterpriseUpload(scope,2));
 checkpoint.clearEnterpriseUpload(scope,2,uploadId);
 assert.equal(values.size,0);
 delete globalThis.localStorage;
});

test('retry fingerprints bind the exact draft and PDF to their attempt and reject changes',async()=>{
 const {createHash}=require('node:crypto');
 const fingerprints=load('enterprise-request-fingerprint.ts',{'expo-crypto':{
  CryptoDigestAlgorithm:{SHA256:'sha256'},
  digestStringAsync:async(algorithm,value)=>createHash(algorithm).update(value).digest('hex'),
 }});
 const requestId='10000000-0000-4000-8000-000000000001';
 const draft={requestId,policyCode:'transport',policyRevision:2,description:'وصف خاص',
  pickupAddress:'صنعاء',pickupLatitude:15,pickupLongitude:44,
  dropoffAddress:'عدن',dropoffLatitude:12,dropoffLongitude:45};
 const original=await fingerprints.createFingerprint(draft);
 assert.equal(original,await fingerprints.createFingerprint({...draft}));
 for(const change of [{description:'وصف آخر'},{policyRevision:3},{pickupLatitude:16},
  {requestId:'10000000-0000-4000-8000-000000000002'}]){
  const changed=await fingerprints.createFingerprint({...draft,...change});
  assert.throws(()=>fingerprints.assertEnterpriseFingerprint(original,changed),fingerprints.EnterpriseFingerprintMismatch);
 }
 const upload={requestId,id:8,revision:3,kind:'manifest',base64:'YWJj'};
 const file=await fingerprints.uploadFingerprint(upload);
 assert.notEqual(file,original);
 for(const change of [{base64:'YWJk'},{id:9},{revision:4},{kind:'invoice'}]){
  const changed=await fingerprints.uploadFingerprint({...upload,...change});
  assert.throws(()=>fingerprints.assertEnterpriseFingerprint(file,changed),fingerprints.EnterpriseFingerprintMismatch);
 }
 fingerprints.assertEnterpriseFingerprint(file,await fingerprints.uploadFingerprint(upload));
});
