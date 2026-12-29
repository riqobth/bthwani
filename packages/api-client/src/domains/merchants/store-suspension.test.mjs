import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({
 resolve(specifier,context,next) {
  try { return next(specifier,context); }
  catch (error) {
   if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
   throw error;
  }
 },
});

const {storeSuspensionOperations,validSetStoreSuspensionInput}=await import('./store-suspension.ts');
const {createClientContext}=await import('../../client-context.ts');
const session={mode:'native',token:'test-token'};
const command={requestId:'00000000-0000-4000-8000-000000000001',revision:'2',state:'suspended',reason:'مراجعة تشغيلية'};
const saved={storeId:10,revision:'3',state:command.state,reason:command.reason};
function fixture(data,status=200){
 const calls=[];
 const context=createClientContext('https://api.example','https://identity.example','native');
 const call=method=>async(path,options)=>{
  calls.push({method,path,options});
  return {data,response:{ok:status===200,status}};
 };
 return {calls,operations:storeSuspensionOperations({...context,api:{GET:call('GET'),PUT:call('PUT')}})};
}

test('operator reads and writes use authenticated scoped routes',async()=>{
 const {operations,calls}=fixture(saved);
 assert.deepEqual(await operations.operatorStoreSuspension(session,10),saved);
 assert.deepEqual(await operations.setStoreSuspension(session,10,command),saved);
 for(const [index,method] of ['GET','PUT'].entries()){
  const call=calls[index];
  assert.equal(call.method,method);
  assert.equal(call.path,'/operator/stores/{id}/order-intake');
  assert.ok(call.options.signal instanceof AbortSignal);
  assert.deepEqual(call.options.headers,{'X-Session-Token':session.token});
  assert.deepEqual(call.options.params,{path:{id:10}});
  assert.deepEqual(call.options.body,index===1?command:undefined);
 }
 assert.equal(calls[0].options.cache,'no-store');
});

test('commands require canonical complete values and valid IDs before sending',async()=>{
 assert.equal(validSetStoreSuspensionInput(command),true);
 assert.equal(validSetStoreSuspensionInput({...command,state:'active',reason:'😀'.repeat(500)}),true);
 const {operations,calls}=fixture(saved);
 for(const input of [null,{}, {...command,extra:true},{...command,requestId:'invalid'},
  {...command,requestId:'00000000-0000-0000-0000-000000000000'}, {...command,revision:'02'},
  {...command,revision:'-1'}, {...command,revision:String(Number.MAX_SAFE_INTEGER)},
  {...command,state:'paused'}, {...command,reason:null}, {...command,reason:''},
  {...command,reason:'line\nbreak'}, {...command,reason:' reason'}, {...command,reason:'reason '}, {...command,reason:'😀'.repeat(501)}]){
  assert.equal(validSetStoreSuspensionInput(input),false);
  await assert.rejects(operations.setStoreSuspension(session,10,input),{status:400});
 }
 for(const id of [0,-1,1.5,Number.MAX_SAFE_INTEGER+1]){
  await assert.rejects(operations.operatorStoreSuspension(session,id),{status:400});
  await assert.rejects(operations.setStoreSuspension(session,id,command),{status:400});
 }
 assert.equal(calls.length,0);
});

test('initial and restored states are distinct and malformed responses fail closed',async()=>{
 const initial={storeId:10,revision:'0',state:'active',reason:null};
 assert.deepEqual(await fixture(initial).operations.operatorStoreSuspension(session,10),initial);
 const restored={storeId:10,revision:'4',state:'active',reason:'تمت المراجعة'};
 assert.deepEqual(await fixture(restored).operations.operatorStoreSuspension(session,10),restored);
 for(const data of [null,[],{}, {...saved,storeId:11},{...saved,revision:'03'},
  {...saved,revision:3},{...saved,state:'paused'},{...saved,reason:null},
  {...saved,reason:' reason '},{...saved,privateField:'secret'},
  {...initial,state:'suspended'},{...initial,reason:'reason'}]){
  await assert.rejects(fixture(data).operations.operatorStoreSuspension(session,10),{status:503});
 }
});

test('write checks exact historical receipt and propagates errors without retry',async()=>{
 const replay=fixture(saved);
 assert.deepEqual(await replay.operations.setStoreSuspension(session,10,command),saved);
 assert.deepEqual(await replay.operations.setStoreSuspension(session,10,command),saved);
 for(const data of [{...saved,revision:'4'},{...saved,state:'active'},{...saved,reason:'different'}]){
  await assert.rejects(fixture(data).operations.setStoreSuspension(session,10,command),{status:503});
 }
 for(const status of [401,403,404,409,503]){
  const {operations,calls}=fixture(undefined,status);
  await assert.rejects(operations.setStoreSuspension(session,10,command),{status});
  assert.equal(calls.length,1);
 }
});
