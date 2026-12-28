import type {ProductClient,Session} from '@bthwani/api-client';

type AlertClient=Pick<ProductClient,'offerAlerts'|'offerPriceAlerts'|'storeOfferInbox'>;

// A failed notification service must not hide unread items from the others.
export async function readOfferAlertUnread(client:AlertClient,session:Session):Promise<number|undefined>{
 const [availability,prices,marketing]=await Promise.allSettled([
  Promise.resolve().then(()=>client.offerAlerts(session)),
  Promise.resolve().then(()=>client.offerPriceAlerts(session)),
  Promise.resolve().then(()=>client.storeOfferInbox(session))
 ]);
 let count=0,known=false;
 if(availability.status==='fulfilled'){known=true;count+=availability.value.filter(x=>x.notified&&!x.read).length}
 if(prices.status==='fulfilled'){known=true;count+=prices.value.filter(x=>x.notified&&!x.read).length}
 if(marketing.status==='fulfilled'){known=true;count+=marketing.value.unreadCount}
 return known?count:undefined;
}
