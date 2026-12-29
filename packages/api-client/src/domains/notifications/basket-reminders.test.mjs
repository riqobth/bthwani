import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {basketReminderOperations,canonicalBasketItems}=await import('./basket-reminders.ts');
const items=[{storeId:2,itemId:3,quantity:2},{storeId:4,itemId:5,quantity:1}];
const requestId='00000000-0000-4000-8000-000000000001';
const pending={id:7,requestId,items,state:'pending',createdAt:'2026-01-01T00:00:00Z',dueAt:'2026-01-02T00:00:00Z',deliveredAt:null,read:false};
test('canonical basket bounds and duplicate rejection',()=>{
 assert.deepEqual(canonicalBasketItems([...items].reverse()),items);
 for(const invalid of [[],[...items,items[0]],[{...items[0],quantity:0}],[{...items[0],quantity:10001}],
  [{...items[0],storeId:0}],[{...items[0],itemId:1.5}]])assert.equal(canonicalBasketItems(invalid),null);
});
test('consent, cancellation, reconciliation and receipts validate owner responses',async()=>{
 let data=pending,seen;
 const call=async(path,options)=>{seen={path,options};return {response:{ok:true},data}};
 const ops=basketReminderOperations({api:{GET:call,POST:call},writeHeaders:s=>({token:s.token}),
  bounded:run=>run(new AbortController().signal)});
 const session={token:'synthetic'};
 assert.deepEqual(await ops.setBasketReminder(session,requestId,[...items].reverse()),pending);
 assert.equal(seen.options.body.consent,true);assert.deepEqual(seen.options.body.items,items);
 assert.equal(seen.options.headers.token,'synthetic');
 await assert.rejects(()=>ops.setBasketReminder(session,'invalid',items));
 await assert.rejects(()=>ops.cancelBasketReminder(session,7));
 assert.deepEqual(await ops.reconcileBasketReminder(session,7,items),pending);
 data={...pending,items:items.map(({storeId,itemId,quantity})=>({itemId,storeId,quantity}))};
 assert.deepEqual((await ops.basketReminder(session)).items,items);
 data={...pending,state:'delivered',deliveredAt:pending.dueAt,read:true};
 assert.deepEqual(await ops.readBasketReminder(session,7),data);
 data={items:[data],more:false};
 assert.deepEqual(await ops.basketReminderHistory(session),data);
 for(const bad of [{...pending,read:true},{...pending,id:8},{...pending,items:[items[1],items[0]]},
  {...pending,state:'delivered',deliveredAt:pending.createdAt},{...pending,private:true}]){
  data=bad;await assert.rejects(()=>ops.reconcileBasketReminder(session,7,items));
 }
});
