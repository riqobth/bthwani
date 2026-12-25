import type {UnsettledOrder} from '@bthwani/api-client';

// Missing captured terms block settlement. Keep these records visible first.
export function settlementAttention(rows:readonly UnsettledOrder[],missingOnly:boolean,orderId?:number){
 const missing=rows.filter(row=>row.commissionBps===null).length;
 const visible=rows.filter(row=>(!missingOnly||row.commissionBps===null)&&(orderId===undefined||row.orderId===orderId));
 visible.sort((a,b)=>Number(b.commissionBps===null)-Number(a.commissionBps===null)||a.orderId-b.orderId);
 return {missing,visible};
}
