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

test('next opening belongs to a valid closed weekly schedule',async()=>{
 const file=path.resolve(__dirname,'../../../packages/api-client/src/validation/stores.ts');
 const {parsePublished}=await import(pathToFileURL(file).href);
 const store={id:7,name:'متجر',city:'عدن',address:'شارع',activity:'بقالة',
  acceptingOrders:true,pauseReason:'',pickupEnabled:true,deliveryEnabled:true,
  scheduleEnabled:true,openNow:false,timeZone:'Asia/Aden',
  weeklyHours:[[{opensAt:'09:00',closesAt:'12:00'}],[],[],[],[],[],[]],
  nextOpeningAt:'2030-01-06T06:00:00Z'};
 assert.equal(parsePublished(store).nextOpeningAt,store.nextOpeningAt);
 for(const invalid of [
  {...store,acceptingOrders:false},
  {...store,openNow:true},
  {...store,scheduleEnabled:false,openNow:true},
  {...store,weeklyHours:[[],[],[],[],[],[],[]]},
  {...store,nextOpeningAt:'2030-02-30T06:00:00Z'},
  {...store,nextOpeningAt:'2030-01-06T06:00:00'},
  {...store,nextOpeningAt:null},
 ])assert.throws(()=>parsePublished(invalid),error=>error.status===503);
});
