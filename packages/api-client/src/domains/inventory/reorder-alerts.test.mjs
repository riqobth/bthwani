import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {reorderInventoryOperations,reorderNotificationOperations}=await import('./reorder-alerts.ts');
const root='00000000-0000-4000-8000-000000000001';
const branch='00000000-0000-4000-8000-000000000002';
const central={stockId:root,branchId:null,name:'المركزي',enabled:true,unit:'قطعة',availableQty:4,threshold:5,revision:'1'};
const location={...central,stockId:branch,branchId:branch,name:'الفرع',enabled:false};
const state={storeId:2,itemId:3,location};
const alert={id:7,storeId:2,itemId:3,stockId:branch,title:'حليب',locationName:'الفرع',unit:'قطعة',
 availableQty:4,threshold:5,triggeredAt:'2026-12-28T12:00:00Z',read:false,measured:false};
function fixture(){
 let data,seen,status=200;
 const request=async(path,options)=>{seen={path,options};return {response:{ok:status===200,status},data}};
 const context={api:{GET:request,PUT:request},headers:()=>({'X-Session-Token':'synthetic'}),
  writeHeaders:()=>({'X-Session-Token':'synthetic'}),bounded:run=>run(new AbortController().signal)};
 return {inventory:reorderInventoryOperations(context),notifications:reorderNotificationOperations(context),
  respond:(value,code=200)=>{data=value;status=code},seen:()=>seen};
}
test('reorder settings enforce Store, item, location, units and revision on reads and writes',async()=>{
 const f=fixture(),s={mode:'browser'};
 f.respond({storeId:2,itemId:3,central,branches:[location],next:null});
 assert.deepEqual(await f.inventory.reorderLocations(s,2,3),{storeId:2,itemId:3,central,branches:[location],next:null});
 assert.equal(f.seen().options.cache,'no-store');
 for(const invalid of [
  {storeId:3,itemId:3,central,branches:[],next:null},
  {storeId:2,itemId:3,central:{...central,enabled:false},branches:[],next:null},
  {storeId:2,itemId:3,central,branches:[location,location],next:null},
  {storeId:2,itemId:3,central,branches:[{...location,threshold:0}],next:null},
  {storeId:2,itemId:3,central,branches:[location],next:branch},
 ]){
  f.respond(invalid);await assert.rejects(()=>f.inventory.reorderLocations(s,2,3));
 }
 f.respond(state);
 assert.deepEqual(await f.inventory.reorderThreshold(s,2,3,branch),state);
 await assert.rejects(()=>f.inventory.reorderThreshold(s,2,3,root));
 const input={revision:'1',unit:'قطعة',threshold:5};
 assert.deepEqual(await f.inventory.setReorderThreshold(s,2,3,branch,input),state);
 for(const invalid of [{...input,revision:'01'},{...input,threshold:0},{...input,unit:''}]){
  await assert.rejects(()=>f.inventory.setReorderThreshold(s,2,3,branch,invalid));
 }
 f.respond(state,409);await assert.rejects(()=>f.inventory.setReorderThreshold(s,2,3,branch,input),e=>e.status===409);
});
test('reorder notifications validate active episodes, ordering and acknowledgements',async()=>{
 const f=fixture(),s={mode:'browser'};
 f.respond({items:[alert],next:null});
 assert.deepEqual(await f.notifications.reorderNotifications(s,2),{items:[alert],next:null});
 for(const invalid of [{...alert,storeId:9},{...alert,availableQty:5},{...alert,measured:null},
  {...alert,triggeredAt:'invalid'},{...alert,extra:true}]){
  f.respond({items:[invalid],next:null});await assert.rejects(()=>f.notifications.reorderNotifications(s,2));
 }
 f.respond({items:[alert,alert],next:null});
 await assert.rejects(()=>f.notifications.reorderNotifications(s,2));
 f.respond(alert);await assert.rejects(()=>f.notifications.readReorderNotification(s,2,7));
 f.respond({...alert,read:true});
 assert.equal((await f.notifications.readReorderNotification(s,2,7)).read,true);
 assert.equal(f.seen().path,'/stores/{id}/reorder-alerts/{alertId}/read');
});
