import assert from 'node:assert/strict';
import test from 'node:test';
const {readOfferAlertUnread}=await import('./offer-alert-unread.ts');
const fail=async()=>{throw new Error('unavailable')};
const available=async()=>[{notified:true,read:false},{notified:true,read:true},{notified:false,read:false}];
const prices=async()=>[{notified:true,read:false}];
const marketing=async()=>({unreadCount:3});
test('counts each source independently when another fails',async()=>{
 assert.equal(await readOfferAlertUnread({offerAlerts:available,offerPriceAlerts:prices,storeOfferInbox:marketing},{}),5);
 assert.equal(await readOfferAlertUnread({offerAlerts:fail,offerPriceAlerts:prices,storeOfferInbox:marketing},{}),4);
 assert.equal(await readOfferAlertUnread({offerAlerts:available,offerPriceAlerts:fail,storeOfferInbox:marketing},{}),4);
 assert.equal(await readOfferAlertUnread({offerAlerts:available,offerPriceAlerts:prices,storeOfferInbox:fail},{}),2);
 assert.equal(await readOfferAlertUnread({offerAlerts:fail,offerPriceAlerts:fail,storeOfferInbox:fail},{}),undefined);
 assert.equal(await readOfferAlertUnread({offerAlerts:()=>{throw new Error('offline')},offerPriceAlerts:prices,storeOfferInbox:fail},{}),1);
});
