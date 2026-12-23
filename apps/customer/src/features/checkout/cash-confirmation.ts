import type {ReviewedCheckout} from '@bthwani/api-client';

// Keep the confirmation local to the exact account and reviewed checkout.
// Sorting a copy makes equivalent line orderings share the same confirmation.
export function cashConfirmationKey(
 scope:string,storeId:number,items:ReviewedCheckout['items'],choice:object,total:number|null
){
 return JSON.stringify([scope,storeId,[...items].sort((a,b)=>a.itemId-b.itemId),choice,total]);
}
