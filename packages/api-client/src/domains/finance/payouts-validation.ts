import {ServiceError} from '../../service-error';
import type {SyntheticMerchantPayoutReceipt,SyntheticMerchantPayoutInput,SyntheticPayoutReview,SyntheticMerchantPayoutDestination} from './contracts';
import {record,storeId,isNonNilUuid,nonnegativeMinor} from '../../validation/primitives';

const uuid=(value:unknown):value is string=>isNonNilUuid(value)&&value===value.toLowerCase();
const provider=(value:unknown)=>value==='synthetic-a'||value==='synthetic-b';
const currency=(value:unknown)=>typeof value==='string'&&/^[A-Z]{3}$/.test(value);
const reason=(value:unknown):value is string=>typeof value==='string'&&!!value&&value===value.trim()&&
 Array.from(value).length<=500&&!/\p{Cc}/u.test(value);

export function validMerchantPayoutInput(value:unknown):value is SyntheticMerchantPayoutInput{
 return record(value)&&!Array.isArray(value)&&Object.keys(value).length===5&&uuid(value.requestId)&&
  provider(value.provider)&&currency(value.currency)&&storeId(value.amountMinor)&&nonnegativeMinor(value.bindingVersion);
}
export function validPayoutReview(value:unknown):value is SyntheticPayoutReview{
 return record(value)&&!Array.isArray(value)&&Object.keys(value).length===2&&
  (value.decision==='approve'||value.decision==='reject')&&reason(value.reason);
}
export function validPayoutRequestId(value:unknown):value is string{return uuid(value);}
export function parseMerchantPayout(value:unknown,requestId?:string):SyntheticMerchantPayoutReceipt{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==13||
  !uuid(value.requestId)||(requestId!==undefined&&value.requestId!==requestId)||
  !storeId(value.merchantId)||!storeId(value.personId)||!provider(value.provider)||
  !uuid(value.walletReference)||!nonnegativeMinor(value.bindingVersion)||!currency(value.currency)||
  !storeId(value.amountMinor)||!storeId(value.holdEntryId)||
  typeof value.status!=='string'||!['pending','approved','confirmed','failed','rejected'].includes(value.status)||
  typeof value.reason!=='string'||
  (value.status==='pending'
   ?value.reason!==''||value.reviewedAt!==null||value.settlementEntryId!==null
   :!reason(value.reason)||typeof value.reviewedAt!=='string'||!Number.isFinite(Date.parse(value.reviewedAt))||
    (value.status==='approved'?value.settlementEntryId!==null:!storeId(value.settlementEntryId))))
  throw new ServiceError(503);
 return value as SyntheticMerchantPayoutReceipt;
}
export function parseMerchantPayouts(value:unknown,merchantScoped:boolean):SyntheticMerchantPayoutReceipt[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(row=>parseMerchantPayout(row));
 if(new Set(rows.map(row=>row.requestId)).size!==rows.length||
  (merchantScoped&&(new Set(rows.map(row=>row.merchantId)).size>1||new Set(rows.map(row=>row.personId)).size>1)))
  throw new ServiceError(503);
 return rows;
}

export function parseMerchantPayoutDestinations(value:unknown):SyntheticMerchantPayoutDestination[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map((row:unknown)=>{
  if(!record(row)||Array.isArray(row)||Object.keys(row).length!==3||!provider(row.provider)||
   !uuid(row.walletReference)||!nonnegativeMinor(row.bindingVersion))throw new ServiceError(503);
  return row as SyntheticMerchantPayoutDestination;
 });
 if(rows.length>2||new Set(rows.map(row=>row.provider)).size!==rows.length)throw new ServiceError(503);
 return rows;
}

export function parseMerchantPayoutCancellation(value:unknown,requestId:string):{requestId:string;cancelled:boolean}{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==2||
  !uuid(value.requestId)||value.requestId!==requestId||typeof value.cancelled!=='boolean')throw new ServiceError(503);
 return {requestId:value.requestId,cancelled:value.cancelled};
}
