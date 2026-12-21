import type {Order} from '@bthwani/api-client';
import {orderReceiptText} from './order-receipt-text';

export async function shareOrderReceipt(order:Order):Promise<void> {
  const url=URL.createObjectURL(new Blob(['\uFEFF',orderReceiptText(order)],{type:'text/plain;charset=utf-8'}));
  try{
    const link=document.createElement('a');
    link.href=url;
    link.download='bthwani-order-'+order.id+'.txt';
    document.body.appendChild(link);
    link.click();
    link.remove();
  }finally{setTimeout(()=>URL.revokeObjectURL(url),1000)}
}
