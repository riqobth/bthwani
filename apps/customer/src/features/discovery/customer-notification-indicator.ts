import type {ProductClient,Session} from '@bthwani/api-client';
import {hasUnreadNotification} from '@bthwani/ui/notification-unread';
import {readOfferAlertUnread} from './offer-alert-unread.ts';

type Client=Pick<ProductClient,'offerAlerts'|'offerPriceAlerts'|'storeOfferInbox'|
 'listCustomerOrderAttentionNotifications'|'listCustomerReservationNotifications'|'inquiryNotifications'|'supportNotifications'|'messageNotifications'|'basketReminderHistory'>;

async function unreadPage<T extends {id:number;read:boolean}>(read:(before?:number)=>Promise<{items:T[];more:boolean}>){
 return hasUnreadNotification<number>(async before=>{
  const page=await read(before),next=page.more?page.items.at(-1)?.id:undefined;
  if(page.more&&(next===undefined||before!==undefined&&next>=before))throw new Error('Invalid notification cursor');
  return {items:page.items,next:next??null};
 });
}

export async function readCustomerNotificationIndicator(client:Client,session:Session){
 const results=await Promise.allSettled([
  Promise.resolve().then(()=>readOfferAlertUnread(client,session)),
  Promise.resolve().then(()=>unreadPage(before=>client.listCustomerOrderAttentionNotifications(session,before))),
  Promise.resolve().then(()=>unreadPage(before=>client.listCustomerReservationNotifications(session,before))),
  Promise.resolve().then(()=>unreadPage(before=>client.inquiryNotifications(session,undefined,before))),
  Promise.resolve().then(()=>client.supportNotifications(session)).then(page=>page.items.length>0),
  Promise.resolve().then(()=>client.messageNotifications(session)).then(page=>page.items.length>0),
  Promise.resolve().then(()=>unreadPage(before=>client.basketReminderHistory(session,before))),
 ]);
 return {
  offerCount:results[0].status==='fulfilled'?results[0].value:undefined,
  operational:results.slice(1).some(result=>result.status==='fulfilled'&&result.value===true),
 };
}
