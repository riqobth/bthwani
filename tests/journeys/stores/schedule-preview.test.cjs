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

test('schedule preview validates inputs and rejects malformed readback',async()=>{
 const file=path.resolve(__dirname,'../../../packages/api-client/src/operations/stores.ts');
 const {storesOperations}=await import(pathToFileURL(file).href);
 const calls=[];
 let reply={savedOpen:true,proposedOpen:false,revision:'4'};
 const operations=storesOperations({
  bounded:fn=>fn(new AbortController().signal),writeHeaders:()=>({}),
  api:{POST:async(...args)=>{calls.push(args);return {response:{ok:true},data:reply}}}
 });
 const input={scheduleEnabled:true,weeklyHours:[[],[],[],[],[],[],[]],closedDates:[],instant:'2030-01-06T18:00:00Z'};
 assert.deepEqual(await operations.previewStoreSchedule({},7,input),reply);
 assert.equal(calls[0][0],'/stores/{id}/schedule-preview');
 assert.deepEqual(calls[0][1].body,input);
 for(const patch of [{weeklyHours:[]},{closedDates:['2030-02-30']},{instant:'2030-02-30T18:00:00Z'},{scheduleEnabled:null}]){
  await assert.rejects(operations.previewStoreSchedule({},7,{...input,...patch}),error=>error.status===400);
 }
 assert.equal(calls.length,1);
 for(const invalid of [{savedOpen:true,proposedOpen:false,revision:'0'},
  {savedOpen:true,proposedOpen:'false',revision:'4'},{savedOpen:true,proposedOpen:false,revision:'4',extra:true}]){
  reply=invalid;
  await assert.rejects(operations.previewStoreSchedule({},7,input),error=>error.status===503);
 }
});
