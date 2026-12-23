const {test}=require('node:test');
const assert=require('node:assert/strict');
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});

test('area preview rejects invalid input and contradictory coverage',async()=>{
 const file=path.resolve(__dirname,'../../../packages/api-client/src/operations/stores.ts');
 const {storesOperations}=await import(pathToFileURL(file).href);
 const calls=[];
 let reply={areaActive:true,savedCovered:false,proposedCovered:true,proposalValid:true,revision:'4'};
 const operations=storesOperations({
  bounded:fn=>fn(new AbortController().signal),writeHeaders:()=>({}),
  api:{POST:async(...args)=>{calls.push(args);return {response:{ok:true},data:reply}}}
 });
 const input={serviceAreaId:7,serviceAreaIds:[7]};
 assert.deepEqual(await operations.previewStoreArea({},3,input),reply);
 assert.equal(calls[0][0],'/stores/{id}/area-preview');
 for(const patch of [{serviceAreaId:0},{serviceAreaIds:[7,7]},{serviceAreaIds:[-1]}]){
  await assert.rejects(operations.previewStoreArea({},3,{...input,...patch}),error=>error.status===400);
 }
 assert.equal(calls.length,1);
 for(const invalid of [{...reply,revision:'0'},{...reply,areaActive:false},{...reply,proposalValid:'true'},{...reply,extra:1}]){
  reply=invalid;
  await assert.rejects(operations.previewStoreArea({},3,input),error=>error.status===503);
 }
});
