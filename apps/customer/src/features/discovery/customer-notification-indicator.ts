import type {ProductClient,Session} from '@bthwani/api-client';
import {readOfferAlertUnread} from './offer-alert-unread.ts';

type Client=Pick<ProductClient,'offerAlerts'|'offerPriceAlerts'|'storeOfferInbox'|
 'listCustomerOrderAttentionNotifications'|'inquiryNotifications'|'supportNotifications'|'messageNotifications'>;

async function unreadPage<T extends {id:number;read:boolean}>(read:(before?:number)=>Promise<{items:T[];more:boolean}>){
 let before:number|undefined;
 for(;;){
  const page=await read(before);
  if(page.items.some(item=>!item.read))return true;
  if(!page.more)return false;
  const next=page.items.at(-1)?.id;
  if(next===undefined||before!==undefined&&next>=before)throw new Error('Invalid notification cursor');
  before=next;
 }
}

export async function readCustomerNotificationIndicator(client:Client,session:Session){
 const results=await Promise.allSettled([
  Promise.resolve().then(()=>readOfferAlertUnread(client,session)),
  Promise.resolve().then(()=>unreadPage(before=>client.listCustomerOrderAttentionNotifications(session,before))),
  Promise.resolve().then(()=>unreadPage(before=>client.inquiryNotifications(session,undefined,before))),
  Promise.resolve().then(()=>client.supportNotifications(session)).then(page=>page.items.length>0),
  Promise.resolve().then(()=>client.messageNotifications(session)).then(page=>page.items.length>0),
 ]);
 return {
  offerCount:results[0].status==='fulfilled'?results[0].value:undefined,
  operational:results.slice(1).some(result=>result.status==='fulfilled'&&result.value===true),
 };
}
