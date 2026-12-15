import { ServiceError } from '../service-error';
import type { Order,OrderLineItem } from '../contracts';
import { record,storeId,nonnegativeMinor,trimmedText } from './primitives';

const orderStatuses=new Set(['pending','accepted','ready','completed','cancelled','rejected']);
function parseOrderLineItem(value:unknown):OrderLineItem{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==6||
  !storeId(value.itemId)||!nonnegativeMinor(value.unitPriceMinor)||!nonnegativeMinor(value.lineTotalMinor)||
  typeof value.quantity!=='number'||!Number.isInteger(value.quantity)||value.quantity<1||value.quantity>10000)throw new ServiceError(503);
 return {
  itemId:value.itemId,
  title:trimmedText(value.title,120,503),
  unit:trimmedText(value.unit,40,503),
  unitPriceMinor:value.unitPriceMinor,
  quantity:value.quantity,
  lineTotalMinor:value.lineTotalMinor
 };
}
export function parseOrder(value:unknown):Order{
 if(!record(value)||Array.isArray(value))throw new ServiceError(503);
 const delivery=value.deliveryStatus;
 if(delivery!==undefined&&(
  typeof delivery!=='string'||!['offered','assigned','authorized','picked_up','delivered','expired'].includes(delivery)||
  value.status!==(delivery==='delivered'?'completed':'ready')
 ))throw new ServiceError(503);
 const payment=value.paymentStatus;
 if(payment!==undefined&&(typeof payment!=='string'||!['unpaid','held','released','settled','not_required'].includes(payment)))throw new ServiceError(503);
 if(Object.keys(value).length!==7+Number(delivery!==undefined)+Number(payment!==undefined)||
  !storeId(value.id)||!storeId(value.storeId)||!nonnegativeMinor(value.totalMinor)||
  typeof value.status!=='string'||!orderStatuses.has(value.status)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  !Array.isArray(value.items))throw new ServiceError(503);
 if(payment!==undefined&&((payment==='not_required')!==(value.totalMinor===0)))throw new ServiceError(503);
 if(value.totalMinor===0&&delivery!==undefined)throw new ServiceError(503);
 return {
  id:value.id,
  storeId:value.storeId,
  status:value.status as Order['status'],
  ...(payment===undefined?{}:{paymentStatus:payment as NonNullable<Order['paymentStatus']>}),
  ...(delivery===undefined?{}:{deliveryStatus:delivery as NonNullable<Order['deliveryStatus']>}),
  currency:value.currency,
  totalMinor:value.totalMinor,
  revision:value.revision,
  items:value.items.map(parseOrderLineItem)
 };
}
export function customerOrder(value:unknown){
 const order=parseOrder(value);
 if(!order.paymentStatus||!order.items.length||new Set(order.items.map(i=>i.itemId)).size!==order.items.length||
    order.items.some(i=>i.unitPriceMinor*i.quantity!==i.lineTotalMinor)||
    order.items.reduce((sum,i)=>sum+i.lineTotalMinor,0)!==order.totalMinor)throw new ServiceError(503);
 return order;
}
export function parseOrders(value:unknown,parse=parseOrder):Order[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parse);
 if(new Set(rows.map(o=>o.id)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
