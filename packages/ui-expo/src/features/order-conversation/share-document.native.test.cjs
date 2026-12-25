const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const Module=require('node:module');
const ts=Module.createRequire(path.resolve(__dirname,'../../../../../package.json'))('typescript-legacy');

function sharingFixture(){
 const events=[];
 let complete,fail;
 const writing=new Promise((resolve,reject)=>{complete=resolve;fail=reject});
 class File{
  constructor(){this.uri='file:///order.pdf';this.exists=false}
  create(){this.exists=true;events.push('create')}
  write(data,options){events.push(['write',data,options]);return writing}
  delete(){this.exists=false;events.push('delete')}
 }
 const mocks={
  expo:{uuid:{v4:()=> 'fixture'}},
  'expo-file-system':{File,Paths:{cache:'/cache'}},
  'expo-sharing':{
   async isAvailableAsync(){return true},
   async shareAsync(uri){events.push(['share',uri])}
  }
 };
 const filename=path.join(__dirname,'share-document.native.ts'),mod=new Module(filename,module);
 mod.filename=filename;
 mod.require=id=>mocks[id]??require(id);
 const js=ts.transpileModule(fs.readFileSync(filename,'utf8'),{
  compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}
 }).outputText;
 mod._compile(js,filename);
 return {events,complete,fail,share:mod.exports.shareOrderDocument};
}

test('sharing waits for the file write and removes the temporary file',async()=>{
 const f=sharingFixture(),pending=f.share({base64:'YWJj'});
 await new Promise(resolve=>setImmediate(resolve));
 assert.deepEqual(f.events,['create',['write','YWJj',{encoding:'base64'}]]);
 f.complete();await pending;
 assert.deepEqual(f.events.slice(2),[['share','file:///order.pdf'],'delete']);
});

test('a failed write is never shared and still removes the temporary file',async()=>{
 const f=sharingFixture(),pending=f.share({base64:'YWJj'});
 await new Promise(resolve=>setImmediate(resolve));
 f.fail(Error('write failed'));
 await assert.rejects(pending,/write failed/);
 assert.deepEqual(f.events,['create',['write','YWJj',{encoding:'base64'}],'delete']);
});
