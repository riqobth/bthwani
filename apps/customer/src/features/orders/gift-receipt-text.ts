import type {Order} from '@bthwani/api-client';

// Only the fields intended for the recipient are included in the shared copy.
export function giftReceiptText(order:Pick<Order,'items'|'status'>,message?:string):string|null{
 if(order.status==='cancelled'||order.status==='rejected'||order.items.length===0)return null;
 return [
  'بثواني · إيصال هدية',
  ...(message?['',message]:[]),
  '',
  ...order.items.map(item=>item.measuredQuantity
   ? `${item.title} · ${item.measuredQuantity.requestedBase} ${item.measuredQuantity.baseUnit}`
   : `${item.title} · ${item.quantity} ${item.unit}`),
 ].join('\n');
}
