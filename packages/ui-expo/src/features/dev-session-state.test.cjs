const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {nativeDevelopmentScope,createNativeSessionSlot}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/ui-expo/src/features/dev-session-state.js'));
const api='http://127.0.0.1:60282', identity='http://127.0.0.1:60281';
const scope=nativeDevelopmentScope(true,'android',api,identity);
const token='synthetic-native-session-for-test';
test('development token storage is opt-in by runtime and exact loopback service pair',()=>{
 assert.ok(scope);
 assert.equal(nativeDevelopmentScope(true,'ios',api+'/',identity+'/'),scope);
 assert.equal(nativeDevelopmentScope(false,'android',api,identity),null);
 assert.equal(nativeDevelopmentScope(true,'web',api,identity),null);
 for(const address of [undefined,'http://localhost:60282','http://127.0.0.2:60282','https://example.invalid','http://127.0.0.1:60282/path','http://x@127.0.0.1:60282','http://127.0.0.1:60282?x','http://127.0.0.1']){
  assert.equal(nativeDevelopmentScope(true,'android',address,identity),null);
 }
});
test('reopens a same-scope token, ignores a changed service pair, and clears on logout',()=>{
 let data=null;
 const slot={read:()=>data,write:x=>{data=x}};
 const one=createNativeSessionSlot(scope,slot);
 one.remember({mode:'native',token});
 assert.deepEqual(createNativeSessionSlot(scope,slot).read(),{mode:'native',token});
 const disabled=createNativeSessionSlot(null,slot);
 assert.equal(disabled.read(),null);
 disabled.remember(null);
 assert.deepEqual(one.read(),{mode:'native',token});
 assert.equal(createNativeSessionSlot(nativeDevelopmentScope(true,'android',api,api),slot).read(),null);
 one.remember(null);
 assert.equal(createNativeSessionSlot(scope,slot).read(),null);
 one.remember({mode:'browser'});
 assert.equal(one.read(),null);
});
test('malformed cache cannot restore a session and storage denial remains a safe miss',()=>{
 for(const value of ['{x',JSON.stringify({scope,token:'evil, bad'}),JSON.stringify({scope,token:[]}),JSON.stringify({scope,token:'a'.repeat(5000)})]){
  assert.equal(createNativeSessionSlot(scope,{read:()=>value,write:()=>{}}).read(),null);
 }
 const denied=createNativeSessionSlot(scope,{read:()=>{throw Error('not available')},write:()=>{throw Error('not available')}});
 assert.equal(denied.read(),null);
 assert.doesNotThrow(()=>denied.remember({mode:'native',token}));
});
