import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId,validCurrencyCode} from '../../validation/primitives';

type Schemas=components['schemas'];
export type InspectedWalletRefundPreview=Schemas['InspectedWalletRefundPreview'];
export type InspectedWalletRefundReceipt=Schemas['InspectedWalletRefundReceipt'];
export type InspectedWalletRefundInput=Schemas['InspectedWalletRefundInput'];
export type InspectedWalletRefundReadback=Schemas['InspectedWalletRefundReadback'];
export type InspectedWalletRefund=InspectedWalletRefundPreview|InspectedWalletRefundReceipt;

const bad=():never=>{throw new ServiceError(503)};
const version=(v:unknown):v is string=>typeof v==='string'&&/^[a-f0-9]{64}$/.test(v);
const uuid=(v:unknown):v is string=>isNonNilUuid(v)&&v===v.toLowerCase();
const object=(v:unknown):v is Record<string,unknown>=>record(v)&&!Array.isArray(v);
export function validInspectedWalletRefundInput(v:unknown):v is InspectedWalletRefundInput{
 return object(v)&&Object.keys(v).length===3&&uuid(v.requestId)&&version(v.version)&&v.reason==='full_return_verified';
}
export function parseInspectedWalletRefund(v:unknown,orderId:number,itemId:number):InspectedWalletRefund{
 if(!object(v)||(v.status!=='eligible'&&v.status!=='recorded')||Object.keys(v).length!==(v.status==='eligible'?12:16)+(v.fundingReversalMinor!==undefined?1:0)||
  (v.fundingReversalMinor!==undefined&&!nonnegativeMinor(v.fundingReversalMinor))||
  v.orderId!==orderId||v.itemId!==itemId||!storeId(v.orderId)||!storeId(v.itemId)||!validCurrencyCode(v.currency)||
  !storeId(v.amountMinor)||v.walletMinor!==v.amountMinor||v.cashMinor!==0||
  !nonnegativeMinor(v.merchantMinor)||!nonnegativeMinor(v.platformMinor)||v.merchantMinor+v.platformMinor!==v.amountMinor||
  !storeId(v.holdEntryId)||!storeId(v.settlementEntryId)||v.holdEntryId===v.settlementEntryId||!version(v.evidenceVersion))return bad();
 if(v.status==='recorded'&&(!uuid(v.requestId)||!storeId(v.refundEntryId)||v.refundEntryId===v.holdEntryId||
  v.refundEntryId===v.settlementEntryId||v.reason!=='full_return_verified'||!isTimestamp(v.recordedAt)))return bad();
 return v as InspectedWalletRefund;
}
function readback(v:unknown,orderId:number,itemId:number):InspectedWalletRefundReadback{
 if(!object(v)||Object.keys(v).length!==7||v.status!=='recorded'||v.orderId!==orderId||v.itemId!==itemId||
  !storeId(v.orderId)||!storeId(v.itemId)||!validCurrencyCode(v.currency)||!storeId(v.amountMinor)||
  !storeId(v.refundEntryId)||!isTimestamp(v.recordedAt))return bad();
 return v as InspectedWalletRefundReadback;
}
function ids(orderId:number,itemId:number){
 if(!storeId(orderId)||!storeId(itemId))throw new ServiceError(400);
 return {orderId,itemId};
}
export function inspectedWalletRefundOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  operatorInspectedWalletRefund:(s:Session,orderId:number,itemId:number)=>bounded(async signal=>{
   const path=ids(orderId,itemId);
   const r=await api.GET('/operator/orders/{orderId}/items/{itemId}/synthetic-refund',{signal,headers:writeHeaders(s),params:{path}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseInspectedWalletRefund(r.data,orderId,itemId);
  }),
  recordInspectedWalletRefund:(s:Session,orderId:number,itemId:number,body:InspectedWalletRefundInput)=>bounded(async signal=>{
   const path=ids(orderId,itemId);
   if(!validInspectedWalletRefundInput(body))throw new ServiceError(400);
   const r=await api.PUT('/operator/orders/{orderId}/items/{itemId}/synthetic-refund',{signal,headers:writeHeaders(s),params:{path},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const receipt=parseInspectedWalletRefund(r.data,orderId,itemId);
   if(receipt.status!=='recorded'||receipt.requestId!==body.requestId||receipt.evidenceVersion!==body.version||receipt.reason!==body.reason)return bad();
   return receipt;
  }),
  customerInspectedWalletRefund:(s:Session,orderId:number,itemId:number)=>bounded(async signal=>{
   const path=ids(orderId,itemId);
   const r=await api.GET('/customer/orders/{orderId}/items/{itemId}/synthetic-refund',{signal,headers:headers(s),params:{path}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return readback(r.data,orderId,itemId);
  }),
  merchantInspectedWalletRefund:(s:Session,orderId:number,itemId:number)=>bounded(async signal=>{
   const path=ids(orderId,itemId);
   const r=await api.GET('/merchant/orders/{orderId}/items/{itemId}/synthetic-refund',{signal,headers:writeHeaders(s),params:{path}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return readback(r.data,orderId,itemId);
  }),
 };
}
