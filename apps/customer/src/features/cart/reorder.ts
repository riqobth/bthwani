import {parseIntegerInput,type Offer,type Order} from '@bthwani/api-client';
import {draftQuantity,editLine,sameOffer,type Cart} from './cart';

export type ReorderRow={line:Order['items'][number];offer?:Offer;state:'available'|'changed'|'unavailable'|'quantity';termsChanged?:boolean};
export function suggestReorderQuantity(row:ReorderRow,cart:Cart){
 const offer=row.offer;
 if(!offer)return 0;
 const current=cart[offer.id];
 if(current&&!sameOffer(current,offer))return 0;
 const quantity=current?draftQuantity(current):0;
 if(quantity===null)return 0;
 return Math.max(0,Math.min(row.line.quantity,Math.min(10000,offer.stockQty)-quantity));
}
export function reorderRows(order:Order,offers:Offer[]):ReorderRow[]{
 const byId=new Map(offers.filter(o=>o.storeId===order.storeId).map(o=>[o.id,o]));
 return order.items.map(line=>{
  if(line.measuredQuantity)return {line,state:'unavailable'};
  const offer=byId.get(line.itemId);
  if(!offer||offer.stockQty<1)return {line,state:'unavailable'};
  const changed=line.title!==offer.title||line.unit!==offer.unit||line.unitPriceMinor!==offer.priceMinor||order.currency!==offer.currency;
  if(line.quantity>offer.stockQty)return {line,offer,state:'quantity',termsChanged:changed};
  return {line,offer,state:changed?'changed':'available'};
 });
}
export function mergeReorder(cart:Cart,rows:ReorderRow[],selected:ReadonlySet<number>,quantities?:ReadonlyMap<number,string>):Cart|null{
 if(!selected.size||[...selected].some(id=>!rows.some(row=>row.line.itemId===id)))return null;
 let next={...cart};
 for(const row of rows){
  if(!selected.has(row.line.itemId))continue;
  if(row.line.measuredQuantity)return null;
  const offer=row.offer;
  if(!Number.isInteger(row.line.quantity)||row.line.quantity<1)return null;
  if(!offer||row.state==='unavailable')return null;
  const rawQty=quantities?.get(row.line.itemId);
  const requested=rawQty!==undefined?parseIntegerInput(rawQty,1,10000):row.line.quantity;
  if(requested===null||!Number.isInteger(requested)||requested<1)return null;
  const current=next[offer.id];
  if(current&&!sameOffer(current,offer))return null;
  const quantity=current?draftQuantity(current):0;
  if(quantity===null||quantity+requested>Math.min(10000,offer.stockQty))return null;
  if(Object.values(next).some(line=>line.expected.currency!==offer.currency))return null;
  next=editLine(next,offer,String(quantity+requested));
 }
 if(!selected.size||Object.keys(next).length>50)return null;
 const total=Object.values(next).reduce((sum,line)=>sum+BigInt(draftQuantity(line)??0)*BigInt(line.expected.priceMinor),0n);
 if(Object.values(next).some(line=>draftQuantity(line)===null)||total>BigInt(Number.MAX_SAFE_INTEGER))return null;
 return next;
}
