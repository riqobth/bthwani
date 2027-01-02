import {ServiceError} from '../../service-error';
import {isNonNilUuid} from '../../validation/primitives';
import type {MerchantPickupCommissionBalance,MerchantPickupCommissionRequest,MerchantPickupCommissionReceipt} from './contracts';

const currency=(v:unknown):v is string=>typeof v==='string'&&/^[A-Z]{3}$/.test(v);
const minor=(v:unknown):v is number=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=0;
export function validPickupCommissionRequest(v:MerchantPickupCommissionRequest):boolean {
 return !!v&&isNonNilUuid(v.requestId)&&v.requestId===v.requestId.toLowerCase()&&currency(v.currency)&&minor(v.amountMinor)&&v.amountMinor>0;
}
export function parsePickupCommissionBalances(v:unknown):MerchantPickupCommissionBalance[]{
 if(!Array.isArray(v)||v.length>17576)throw new ServiceError(503);
 let previous='';
 return v.map((row:unknown)=>{
  if(!row||typeof row!=='object')throw new ServiceError(503);
  const r=row as MerchantPickupCommissionBalance;
  if(!currency(r.currency)||r.currency<=previous||!minor(r.outstandingMinor)||!minor(r.availableMinor))throw new ServiceError(503);
  previous=r.currency;
  return {currency:r.currency,outstandingMinor:r.outstandingMinor,availableMinor:r.availableMinor};
 });
}
export function parsePickupCommissionReceipt(v:unknown,input:MerchantPickupCommissionRequest):MerchantPickupCommissionReceipt{
 if(!v||typeof v!=='object')throw new ServiceError(503);
 const r=v as MerchantPickupCommissionReceipt;
 if(r.requestId!==input.requestId||r.currency!==input.currency||r.amountMinor!==input.amountMinor||!minor(r.entryId)||r.entryId===0)
  throw new ServiceError(503);
 return {requestId:r.requestId,currency:r.currency,amountMinor:r.amountMinor,entryId:r.entryId};
}
