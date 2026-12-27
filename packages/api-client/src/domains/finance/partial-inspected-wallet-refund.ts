import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,record,storeId,validCurrencyCode} from '../../validation/primitives';
import {parseInspectedWalletRefund} from './inspected-wallet-refund';

type Schemas=components['schemas'];
export type PartialInspectedWalletRefundPreview=Schemas['PartialInspectedWalletRefundPreview'];
export type PartialInspectedWalletRefundReceipt=Schemas['PartialInspectedWalletRefundReceipt'];
export type PartialInspectedWalletRefundInput=Schemas['PartialInspectedWalletRefundInput'];
export type PartialInspectedWalletRefundReadback=Schemas['PartialInspectedWalletRefundReadback'];
export type PartialInspectedWalletRefund=PartialInspectedWalletRefundPreview|PartialInspectedWalletRefundReceipt;
const bad=():never=>{throw new ServiceError(503)};
const object=(v:unknown):v is Record<string,unknown>=>record(v)&&!Array.isArray(v);
function quantities(v:Record<string,unknown>){
 return storeId(v.soldQuantity)&&storeId(v.returnedQuantity)&&v.returnedQuantity<=v.soldQuantity;
}
export function validPartialInspectedWalletRefundInput(v:unknown):v is PartialInspectedWalletRefundInput{
 return object(v)&&Object.keys(v).length===3&&isNonNilUuid(v.requestId)&&v.requestId===v.requestId.toLowerCase()&&
  typeof v.version==='string'&&/^[a-f0-9]{64}$/.test(v.version)&&v.reason==='partial_return_verified';
}
export function parsePartialInspectedWalletRefund(v:unknown,orderId:number,itemId:number):PartialInspectedWalletRefund{
 if(!object(v)||!quantities(v))return bad();
 const {soldQuantity,returnedQuantity,...base}=v;
 if(base.status==='recorded'){
  if(base.reason!=='partial_return_verified')return bad();
  base.reason='full_return_verified';
 }
 parseInspectedWalletRefund(base,orderId,itemId);
 return {...v,soldQuantity,returnedQuantity} as PartialInspectedWalletRefund;
}
function readback(v:unknown,orderId:number,itemId:number):PartialInspectedWalletRefundReadback{
 if(!object(v)||Object.keys(v).length!==9||!quantities(v)||v.status!=='recorded'||v.orderId!==orderId||
  v.itemId!==itemId||!storeId(v.orderId)||!storeId(v.itemId)||!validCurrencyCode(v.currency)||
  !storeId(v.amountMinor)||!storeId(v.refundEntryId)||!isTimestamp(v.recordedAt))return bad();
 return v as PartialInspectedWalletRefundReadback;
}
function ids(orderId:number,itemId:number){
 if(!storeId(orderId)||!storeId(itemId))throw new ServiceError(400);
 return {orderId,itemId};
}
export function partialInspectedWalletRefundOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  operatorPartialInspectedWalletRefund:(s:Session,orderId:number,itemId:number)=>bounded(async signal=>{
   const r=await api.GET('/operator/orders/{orderId}/items/{itemId}/synthetic-partial-refund',{signal,headers:writeHeaders(s),params:{path:ids(orderId,itemId)}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parsePartialInspectedWalletRefund(r.data,orderId,itemId);
  }),
  recordPartialInspectedWalletRefund:(s:Session,orderId:number,itemId:number,body:PartialInspectedWalletRefundInput)=>bounded(async signal=>{
   if(!validPartialInspectedWalletRefundInput(body))throw new ServiceError(400);
   const r=await api.PUT('/operator/orders/{orderId}/items/{itemId}/synthetic-partial-refund',{signal,headers:writeHeaders(s),params:{path:ids(orderId,itemId)},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const receipt=parsePartialInspectedWalletRefund(r.data,orderId,itemId);
   if(receipt.status!=='recorded'||receipt.requestId!==body.requestId||receipt.evidenceVersion!==body.version||receipt.reason!==body.reason)return bad();
   return receipt;
  }),
  customerPartialInspectedWalletRefund:(s:Session,orderId:number,itemId:number)=>bounded(async signal=>{
   const r=await api.GET('/customer/orders/{orderId}/items/{itemId}/synthetic-partial-refund',{signal,headers:headers(s),params:{path:ids(orderId,itemId)}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return readback(r.data,orderId,itemId);
  }),
  merchantPartialInspectedWalletRefund:(s:Session,orderId:number,itemId:number)=>bounded(async signal=>{
   const r=await api.GET('/merchant/orders/{orderId}/items/{itemId}/synthetic-partial-refund',{signal,headers:writeHeaders(s),params:{path:ids(orderId,itemId)}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return readback(r.data,orderId,itemId);
  }),
 };
}
