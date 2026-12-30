import {parseIntegerInput,type Offer,type Order} from '@bthwani/api-client';
import {draftQuantity,sameOffer,type Cart} from './cart';
import {addSharedOffers,type SharedOffer} from './shared-list-cart';

export type ReorderRow={line:Order['items'][number];offer?:Offer;state:'available'|'changed'|'unverified'|'unavailable'};
export function suggestReorderQuantity(row:ReorderRow,cart:Cart){
 const offer=row.offer;
 if(!offer)return 0;
 const current=cart[offer.id];
 if(current&&!sameOffer(current,offer))return 0;
 const quantity=current?draftQuantity(current):0;
 if(quantity===null)return 0;
 return Math.max(0,Math.min(row.line.quantity,10000-quantity,(offer.purchaseLimit??10000)-quantity));
}
export function reorderRows(order:Order,offers:Offer[]):ReorderRow[]{
 const byId=new Map(offers.filter(o=>o.storeId===order.storeId).map(o=>[o.id,o]));
 return order.items.map(line=>{
  if(line.measuredQuantity)return {line,state:'unavailable'};
  const offer=byId.get(line.itemId);
  if(!offer||!offer.catalogIdentityVersion||offer.orderingHoursOpen===false)return {line,state:'unavailable'};
  if(!line.catalogIdentityVersion)return {line,offer,state:'unverified'};
  const changed=line.catalogIdentityVersion!==offer.catalogIdentityVersion||line.title!==offer.title||line.unit!==offer.unit||line.unitPriceMinor!==offer.priceMinor||order.currency!==offer.currency;
  return {line,offer,state:changed?'changed':'available'};
 });
}
export function mergeReorder(cart:Cart,rows:ReorderRow[],selected:ReadonlySet<number>,quantities:ReadonlyMap<number,string>):Cart|null{
 const additions:SharedOffer[]=[];
 for(const row of rows){
  if(!selected.has(row.line.itemId))continue;
  const quantity=parseIntegerInput(quantities.get(row.line.itemId)??'',1,10000);
  if(quantity===null||!row.offer||row.state==='unavailable'||row.line.measuredQuantity)return null;
  additions.push({offer:row.offer,quantity});
 }
 if(additions.length!==selected.size||!additions[0])return null;
 return addSharedOffers(cart,additions,additions[0].offer.storeId);
}
