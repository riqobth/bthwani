import type {InspectedWalletRefundReadback,PartialInspectedWalletRefundReadback,Order} from '@bthwani/api-client';

export function matchesRefundLine(
 receipt:InspectedWalletRefundReadback|PartialInspectedWalletRefundReadback,
 orderId:number,currency:string,item:Order['items'][number],returned:number,
){
 return receipt.orderId===orderId && receipt.itemId===item.itemId &&
  receipt.currency===currency && receipt.amountMinor<=item.lineTotalMinor &&
  ('soldQuantity' in receipt
   ? receipt.soldQuantity===item.quantity && receipt.returnedQuantity===returned
   : returned===item.quantity);
}
