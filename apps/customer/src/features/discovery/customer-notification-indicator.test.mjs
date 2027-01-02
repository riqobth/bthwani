import assert from 'node:assert/strict';
import test from 'node:test';
const {readCustomerNotificationIndicator}=await import('./customer-notification-indicator.ts');
const empty=async()=>({items:[],more:false});
const fail=()=>{throw new Error('unavailable')};
const client=()=>({
 offerAlerts:async()=>[],offerPriceAlerts:async()=>[],storeOfferInbox:async()=>({unreadCount:0}),
 listCustomerOrderAttentionNotifications:empty,listCustomerReservationNotifications:empty,inquiryNotifications:empty,supportNotifications:empty,messageNotifications:empty,basketReminderHistory:empty,
});
test('includes each operational source and preserves offer counts',async()=>{
 for(const name of ['listCustomerOrderAttentionNotifications','listCustomerReservationNotifications','inquiryNotifications','supportNotifications','messageNotifications','basketReminderHistory']){
  const api=client();
  api[name]=async()=>({items:[{id:1,read:false}],more:false});
  assert.deepEqual(await readCustomerNotificationIndicator(api,{}),{offerCount:0,operational:true});
 }
 const api=client();api.storeOfferInbox=async()=>({unreadCount:3});
 assert.deepEqual(await readCustomerNotificationIndicator(api,{}),{offerCount:3,operational:false});
});
test('scans read pages, stops on unread, and isolates failed sources',async()=>{
 const api=client(),seen=[];
 api.listCustomerOrderAttentionNotifications=async (_session,before)=>{
  seen.push(before);
  return before===undefined?{items:[{id:9,read:true}],more:true}:{items:[{id:4,read:false}],more:false};
 };
 api.inquiryNotifications=fail;api.supportNotifications=fail;api.offerAlerts=fail;
 assert.deepEqual(await readCustomerNotificationIndicator(api,{}),{offerCount:0,operational:true});
 assert.deepEqual(seen,[undefined,9]);
 api.listCustomerOrderAttentionNotifications=async()=>({items:[{id:9,read:true}],more:true});
 assert.deepEqual(await readCustomerNotificationIndicator(api,{}),{offerCount:0,operational:false});
});
