import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){try{return next(specifier,context)}catch(error){
 if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);throw error;
}}});
const {storeOfferMarketingOperations}=await import('./store-offer-marketing.ts');
const follow={storeId:4,following:true,published:true,marketingEnabled:true};
const message={itemId:8,storeId:4,storeName:'Store',title:'Rice',withdrawn:false,read:false,measured:false,deliveredAt:'2026-01-02T09:00:00Z'};
test('validates scoped consent and read receipts',async()=>{
 let data=follow,seen;
 const request=async(path,options)=>{seen={path,options};return {response:{ok:true},data}};
 const ops=storeOfferMarketingOperations({api:{GET:request,PUT:request,DELETE:request},
  writeHeaders:s=>({'X-Session-Token':s.token}),bounded:run=>run(new AbortController().signal)});
 assert.deepEqual(await ops.setStoreOfferFollow({token:'a'},4,true),follow);
 assert.equal(seen.options.headers['X-Session-Token'],'a');
 for(const invalid of [{...follow,storeId:5},{...follow,following:'true'},{...follow,privateId:3}]){
  data=invalid;await assert.rejects(()=>ops.storeOfferFollow({},4));
 }
 data={...follow,following:false};assert.deepEqual(await ops.setStoreOfferFollow({},4,false),data);
 data={...message,read:true};assert.deepEqual(await ops.readStoreOfferMessage({},8),data);
 for(const invalid of [{...message,itemId:9},{...message,deliveredAt:'bad'},{...message,title:' '},message]){
  data=invalid;await assert.rejects(()=>ops.readStoreOfferMessage({},8));
 }
});
test('rejects duplicate, unordered and out-of-cursor pages',async()=>{
 let data={items:[message],more:false,unreadCount:1};const ops=storeOfferMarketingOperations({api:{GET:async()=>({response:{ok:true},data})},
  writeHeaders:()=>({}),bounded:run=>run(new AbortController().signal)});
 assert.deepEqual(await ops.storeOfferInbox({},9),data);
 data={items:[{...message,itemId:2,deliveredAt:'2026-01-03T09:00:00Z'},message],more:false,unreadCount:2};
 assert.deepEqual(await ops.storeOfferInbox({},1),data);
 for(const invalid of [[message,message],[{...message,itemId:9}],[{...message,extra:true}],[message,{...message,itemId:7,deliveredAt:'2026-01-03T09:00:00Z'}]]){
  data={items:invalid,more:false,unreadCount:2};await assert.rejects(()=>ops.storeOfferInbox({},9));
 }
 data=[{storeId:4,name:'Store',published:false}];assert.deepEqual(await ops.followedOfferStores({}),data);
 data=[...data,...data];await assert.rejects(()=>ops.followedOfferStores({}));
});
