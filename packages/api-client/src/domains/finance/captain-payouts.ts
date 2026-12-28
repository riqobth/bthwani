import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {SyntheticMerchantPayoutReceipt,SyntheticCaptainPayoutInput,SyntheticPayoutReview} from './contracts';
import {ServiceError} from '../../service-error';
import {record} from '../../validation/primitives';
import {parseMerchantPayout,parseMerchantPayoutDestinations,parseMerchantPayoutCancellation,validMerchantPayoutInput,validPayoutRequestId,validPayoutReview} from './payouts-validation';

export type SyntheticCaptainPayoutReceipt=Omit<SyntheticMerchantPayoutReceipt,'merchantId'> & {captainId:number};
function parse(value:unknown,id?:string):SyntheticCaptainPayoutReceipt{
 if(!record(value)||Array.isArray(value)||'merchantId' in value||!('captainId' in value))throw new ServiceError(503);
 const {captainId,...rest}=value;
 const {merchantId,...receipt}=parseMerchantPayout({...rest,merchantId:captainId},id);
 return {...receipt,captainId:merchantId};
}
function list(value:unknown,scoped:boolean):SyntheticCaptainPayoutReceipt[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(v=>parse(v));
 if(new Set(rows.map(r=>r.requestId)).size!==rows.length ||
  (scoped&&(new Set(rows.map(r=>r.captainId)).size>1||new Set(rows.map(r=>r.personId)).size>1)))throw new ServiceError(503);
 return rows;
}
export function captainPayoutOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  captainPayoutDestinations:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/captain/payout-destinations',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseMerchantPayoutDestinations(r.data);
  }),
  captainPayouts:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/captain/payouts',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return list(r.data,true);
  }),
  captainPayout:(s:Session,requestId:string)=>bounded(async signal=>{
   if(!validPayoutRequestId(requestId))throw new ServiceError(400);
   const r=await api.GET('/captain/payouts/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parse(r.data,requestId);
  }),
  cancelCaptainPayout:(s:Session,requestId:string)=>bounded(async signal=>{
   if(!validPayoutRequestId(requestId))throw new ServiceError(400);
   const r=await api.POST('/captain/payouts/{requestId}/cancel',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseMerchantPayoutCancellation(r.data,requestId);
  }),
  requestCaptainPayout:(s:Session,body:SyntheticCaptainPayoutInput)=>bounded(async signal=>{
   if(!validMerchantPayoutInput(body))throw new ServiceError(400);
   const r=await api.POST('/captain/payouts',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parse(r.data,body.requestId);
   if(saved.provider!==body.provider||saved.currency!==body.currency||saved.amountMinor!==body.amountMinor||saved.bindingVersion!==body.bindingVersion)throw new ServiceError(503);
   return saved;
  }),
  captainPayoutQueue:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/captain-payouts',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return list(r.data,false);
  }),
  operatorCaptainPayout:(s:Session,requestId:string)=>bounded(async signal=>{
   if(!validPayoutRequestId(requestId))throw new ServiceError(400);
   const r=await api.GET('/operator/captain-payouts/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parse(r.data,requestId);
  }),
  reviewCaptainPayout:(s:Session,requestId:string,body:SyntheticPayoutReview)=>bounded(async signal=>{
   if(!validPayoutRequestId(requestId)||!validPayoutReview(body))throw new ServiceError(400);
   const r=await api.POST('/operator/captain-payouts/{requestId}/review',{signal,headers:writeHeaders(s),params:{path:{requestId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parse(r.data,requestId);
   if(saved.reason!==body.reason||(body.decision==='reject'?saved.status!=='rejected':!['approved','confirmed','failed'].includes(saved.status)))throw new ServiceError(503);
   return saved;
  }),
  reconcileCaptainPayout:(s:Session,requestId:string)=>bounded(async signal=>{
   if(!validPayoutRequestId(requestId))throw new ServiceError(400);
   const r=await api.POST('/operator/captain-payouts/{requestId}/reconcile',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=parse(r.data,requestId);
   if(!['approved','confirmed','failed'].includes(saved.status))throw new ServiceError(503);
   return saved;
  }),
 };
}
