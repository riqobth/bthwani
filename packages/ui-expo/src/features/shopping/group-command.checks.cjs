const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const Module=require('node:module');
const ts=Module.createRequire(path.resolve(__dirname,'../../../../../package.json'))('typescript-legacy');
const first='b0000000-0000-4000-8000-000000000001';
const second='b0000000-0000-4000-8000-000000000002';

function fixture(os){
 const secure=new Map(),local=new Map();
 const storage=map=>({getItem:k=>map.get(k)??null,setItem:(k,v)=>map.set(k,v),removeItem:k=>map.delete(k)});
 const web=storage(local),native=storage(secure);
 const mocks={'react-native':{Platform:{OS:os}},'expo-secure-store':{...native,WHEN_UNLOCKED_THIS_DEVICE_ONLY:1},
  '@bthwani/api-client':{isNonNilUuid:v=>v===first||v===second}};
 const filename=path.join(__dirname,'group-command.ts'),mod=new Module(filename,module);
 mod.filename=filename;mod.require=id=>mocks[id]??require(id);
 const js=ts.transpileModule(fs.readFileSync(filename,'utf8'),{
  compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}
 }).outputText;
 const old=globalThis.localStorage;globalThis.localStorage=web;
 try{mod._compile(js,filename)}finally{globalThis.localStorage=old}
 return {api:mod.exports,secure,local,web};
}
test('native shopping commands persist identities within the account and purpose only',()=>{
 const {api,secure,local}=fixture('android'),a='a'.repeat(64),b='b'.repeat(64);
 assert.equal(api.shoppingGroupCommand(a,'ack.1',()=>first),first);
 assert.equal(api.shoppingGroupCommand(a,'ack.1',()=>second),first);
 assert.equal(api.shoppingGroupCommand(b,'ack.1',()=>second),second);
 assert.equal(api.shoppingGroupCommand(a,'return.1',()=>second),second);
 assert.equal(local.size,0);
 assert.deepEqual([...secure.values()],[first,second,second]);
 api.clearShoppingGroupCommand(a,'ack.1');
 assert.equal(api.shoppingGroupCommand(a,'ack.1',()=>second),second);
 assert.throws(()=>api.shoppingGroupCommand('invalid','ack.1',()=>first));
 assert.throws(()=>api.shoppingGroupCommand(a,'bad purpose',()=>first));
 assert.throws(()=>api.shoppingGroupCommand(a,'confirm.1',()=> 'not-a-command'));
});
test('web shopping commands use local storage and remove only the selected checkpoint',()=>{
 const {api,secure,local,web}=fixture('web'),old=globalThis.localStorage,scope='a'.repeat(64);
 globalThis.localStorage=web;
 try{
  api.shoppingGroupCommand(scope,'ack.1',()=>first);
  api.shoppingGroupCommand(scope,'return.1',()=>second);
  api.clearShoppingGroupCommand(scope,'ack.1');
  assert.equal(local.size,1);assert.equal(secure.size,0);
  assert.equal(api.shoppingGroupCommand(scope,'return.1',()=>first),second);
 }finally{globalThis.localStorage=old}
});
