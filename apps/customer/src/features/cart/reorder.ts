import type {Offer,Order} from '@bthwani/api-client';
import {draftQuantity,editLine,sameOffer,type Cart} from './cart';

export type ReorderRow={line:Order['items'][number];offer?:Offer;state:'available'|'changed'|'unavailable'|'quantity'};
export function reorderRows(order:Order,offers:Offer[]):ReorderRow[]{
 const byId=new Map(offers.filter(o=>o.storeId===order.storeId).map(o=>[o.id,o]));
 return order.items.map(line=>{
  const offer=byId.get(line.itemId);
  if(!offer||offer.stockQty<1)return {line,state:'unavailable'};
  if(line.quantity>offer.stockQty)return {line,offer,state:'quantity'};
  const changed=line.title!==offer.title||line.unit!==offer.unit||line.unitPriceMinor!==offer.priceMinor||order.currency!==offer.currency;
  return {line,offer,state:changed?'changed':'available'};
 });
}
export function mergeReorder(cart:Cart,rows:ReorderRow[],selected:ReadonlySet<number>):Cart|null{
 if(!selected.size||[...selected].some(id=>!rows.some(row=>row.line.itemId===id)))return null;
 let next={...cart};
 for(const row of rows){
  if(!selected.has(row.line.itemId))continue;
  const offer=row.offer;
  if(!Number.isInteger(row.line.quantity)||row.line.quantity<1)return null;
  if(!offer||row.state==='unavailable'||row.state==='quantity')return null;
  const current=next[offer.id];
  if(current&&!sameOffer(current,offer))return null;
  const quantity=current?draftQuantity(current):0;
  if(quantity===null||quantity+row.line.quantity>Math.min(10000,offer.stockQty))return null;
  if(Object.values(next).some(line=>line.expected.currency!==offer.currency))return null;
  next=editLine(next,offer,String(quantity+row.line.quantity));
 }
 if(!selected.size||Object.keys(next).length>50)return null;
 const total=Object.values(next).reduce((sum,line)=>sum+BigInt(draftQuantity(line)??0)*BigInt(line.expected.priceMinor),0n);
 if(Object.values(next).some(line=>draftQuantity(line)===null)||total>BigInt(Number.MAX_SAFE_INTEGER))return null;
 return next;
}
