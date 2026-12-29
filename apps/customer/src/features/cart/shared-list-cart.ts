import type {Offer} from '@bthwani/api-client';
import {draftQuantity,editLine,sameOffer,type Cart,type StoreCarts} from './cart';

export type SharedOffer={offer:Offer;quantity:number};

export function sameSharedOffers(before:readonly Offer[],after:readonly Offer[],ids:readonly number[]){
 return ids.every(id=>{
  const a=before.find(x=>x.id===id),b=after.find(x=>x.id===id);
  return !!a&&!!b&&a.storeId===b.storeId&&a.title===b.title&&a.unit===b.unit&&
   a.priceMinor===b.priceMinor&&a.currency===b.currency&&
   a.purchaseLimit===b.purchaseLimit&&a.orderingHoursOpen===b.orderingHoursOpen;
 });
}

// Merge only after the recipient reviews current offers. Existing cart terms stay intact.
export function addSharedOffers(cart:Cart,rows:readonly SharedOffer[],storeId:number):Cart|null{
 if(!rows.length||new Set(rows.map(r=>r.offer.id)).size!==rows.length)return null;
 let next={...cart};
 for(const {offer,quantity} of rows){
  if(offer.storeId!==storeId||offer.orderingHoursOpen===false||!Number.isSafeInteger(quantity)||quantity<1)return null;
  const current=next[offer.id];
  if(current&&!sameOffer(current,offer))return null;
  const count=current?draftQuantity(current):0;
  if(count===null||(offer.purchaseLimit!==undefined&&count+quantity>offer.purchaseLimit))return null;
  if(Object.values(next).some(line=>line.expected.currency!==offer.currency))return null;
  next=editLine(next,offer,String(count+quantity));
 }
 // Validate merged quantities against the same limits as checkout drafts.
 const lines=Object.values(next);
 if(lines.length>50)return null;
 let total=0n;
 for(const line of lines){
  const quantity=draftQuantity(line);
  if(quantity===null||quantity<1)return null;
  total+=BigInt(quantity)*BigInt(line.expected.priceMinor);
 }
 return total<=BigInt(Number.MAX_SAFE_INTEGER)?next:null;
}

export function addSharedList(stores:StoreCarts,groups:ReadonlyArray<{storeId:number;rows:SharedOffer[]}>):StoreCarts|null{
 if(!groups.length||new Set(groups.map(g=>g.storeId)).size!==groups.length)return null;
 const next={...stores};
 for(const {storeId,rows} of groups){
  const cart=addSharedOffers(next[storeId]??{},rows,storeId);
  if(!cart)return null;
  next[storeId]=cart;
 }
 return next;
}
