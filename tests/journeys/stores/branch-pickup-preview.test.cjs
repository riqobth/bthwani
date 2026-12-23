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

test('branch pickup preview rejects contradictory listing and invalid drafts',async()=>{
 const file=path.resolve(__dirname,'../../../packages/api-client/src/operations/stores.ts');
 const {storesOperations}=await import(pathToFileURL(file).href);
 const calls=[];
 let reply={storePublished:true,pickupEnabled:true,areaActive:true,savedListed:false,proposedListed:true,revision:'0'};
 const operations=storesOperations({
  bounded:fn=>fn(new AbortController().signal),writeHeaders:()=>({}),
  api:{POST:async(...args)=>{calls.push(args);return {response:{ok:true},data:reply}}}
 });
 const input={branchId:'89920000-0000-4000-8000-000000000005',serviceAreaId:7,enabled:true,pickupPublic:true};
 assert.deepEqual(await operations.previewBranchPickup({},3,input),reply);
 assert.equal(calls[0][0],'/stores/{id}/branch-pickup-preview');
 for(const patch of [{branchId:'bad'},{serviceAreaId:0},{enabled:null},{pickupPublic:null}]){
  await assert.rejects(operations.previewBranchPickup({},3,{...input,...patch}),error=>error.status===400);
 }
 assert.equal(calls.length,1);
 for(const invalid of [{...reply,areaActive:false},{...reply,pickupEnabled:false},{...reply,storePublished:false},
  {...reply,proposedListed:false,pickupEnabled:'yes'},
  {...reply,revision:'-1'},{...reply,extra:1}]){
  reply=invalid;
  await assert.rejects(operations.previewBranchPickup({},3,input),error=>error.status===503);
 }
});
