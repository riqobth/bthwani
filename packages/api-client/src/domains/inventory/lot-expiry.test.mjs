import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {lotExpiryOperations}=await import('./lot-expiry.ts');
const id='00000000-0000-4000-8000-000000000001';
const item={balanceId:id,lotId:id,stockId:id,itemId:2,title:'تمر',locationName:'المركزي',
 unit:'غرام',code:'LOT',expiresOn:'2026-12-31',quantity:2,measured:true,read:false};
function fixture(){
 let data,status=200,seen;
 const request=async(path,options)=>{seen={path,options};return {response:{ok:status===200,status},data}};
 const operations=lotExpiryOperations({api:{GET:request,PUT:request},headers:()=>({}),writeHeaders:()=>({}),
  bounded:run=>run(new AbortController().signal)});
 return {operations,respond:(value,code=200)=>{data=value;status=code},seen:()=>seen};
}
test('expiry preferences require bounded days and versioned readback',async()=>{
 const f=fixture(),s={mode:'browser'};
 f.respond({days:null,revision:'0'});assert.deepEqual(await f.operations.lotExpiryPreference(s,1),{days:null,revision:'0'});
 const input={days:7,revision:'0'};f.respond({days:7,revision:'1'});
 assert.deepEqual(await f.operations.setLotExpiryPreference(s,1,input),{days:7,revision:'1'});
 await assert.rejects(()=>f.operations.setLotExpiryPreference(s,1,{days:91,revision:'0'}));
 await assert.rejects(()=>f.operations.setLotExpiryPreference(s,1,{days:7,revision:'01'}));
 f.respond({days:7,revision:'2'});await assert.rejects(()=>f.operations.setLotExpiryPreference(s,1,input));
 f.respond({},409);await assert.rejects(()=>f.operations.setLotExpiryPreference(s,1,input),e=>e.status===409);
});
test('expiry alerts validate dates, identity, pagination and acknowledgement',async()=>{
 const f=fixture(),s={mode:'browser'};
 f.respond({items:[item],next:null});assert.deepEqual(await f.operations.lotExpiryAlerts(s,1),{items:[item],next:null});
 for(const bad of [{...item,expiresOn:'2026-02-31'},{...item,quantity:0},{...item,stockId:'bad'},{...item,extra:true}]){
  f.respond({items:[bad],next:null});await assert.rejects(()=>f.operations.lotExpiryAlerts(s,1));
 }
 f.respond({items:[item,item],next:null});await assert.rejects(()=>f.operations.lotExpiryAlerts(s,1));
 f.respond({...item,read:true});assert.equal((await f.operations.readLotExpiryAlert(s,1,id,item.expiresOn)).read,true);
 await assert.rejects(()=>f.operations.readLotExpiryAlert(s,1,id,'2026-12-30'));
});
