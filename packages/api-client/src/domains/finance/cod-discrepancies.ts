import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {CodDiscrepancy} from './contracts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,storeId,validDraftText} from '../../validation/primitives';

export function parseCodDiscrepancy(value:unknown):CodDiscrepancy {
 if(!value||typeof value!=='object'||Array.isArray(value))throw new ServiceError(503);
 const v=value as Record<string,unknown>;
 if(!storeId(v.orderId)||!storeId(v.captainPersonId)||!storeId(v.storeId)||!storeId(v.expectedMinor)||
  typeof v.netCashMinor!=='number'||!Number.isSafeInteger(v.netCashMinor)||v.netCashMinor<0||
  typeof v.differenceMinor!=='number'||!Number.isSafeInteger(v.differenceMinor)||v.differenceMinor===0||
  v.differenceMinor!==v.netCashMinor-v.expectedMinor||typeof v.currency!=='string'||!/^[A-Z]{3}$/.test(v.currency)||
  !isNonNilUuid(v.requestId)||typeof v.createdAt!=='string'||!Number.isFinite(Date.parse(v.createdAt))||
  v.status!=='under_review')throw new ServiceError(503);
 return v as CodDiscrepancy;
}

export function parseCodDiscrepancies(value:unknown):CodDiscrepancy[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseCodDiscrepancy);
 if(new Set(rows.map(r=>r.orderId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}

export function codDiscrepancyOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  captainCodDiscrepancies:(s:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/captain/cod-discrepancies',{signal,headers:headers(s),params:{query:{...(before===undefined?{}:{before})}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=parseCodDiscrepancies(r.data);
   if(rows.length>100||rows.some((row,i)=>row.orderId>=(i===0?before??Infinity:(rows[i-1]?.orderId??Infinity))))throw new ServiceError(503);
   return rows;
  }),
  reportCaptainCodDiscrepancy:(s:Session,id:number,requestId:string,netCashMinor:number)=>bounded(async signal=>{
   if(!storeId(id)||!isNonNilUuid(requestId)||!Number.isSafeInteger(netCashMinor)||netCashMinor<0)throw new ServiceError(400);
   const r=await api.POST('/captain/deliveries/{id}/cod-discrepancy',{signal,headers:writeHeaders(s),
    params:{path:{id}},body:{requestId,netCashMinor}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=parseCodDiscrepancy(r.data);
   if(row.orderId!==id||row.requestId!==requestId||row.netCashMinor!==netCashMinor)throw new ServiceError(503);
   return row;
  }),
  readCaptainCodDiscrepancy:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/captain/deliveries/{id}/cod-discrepancy',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=parseCodDiscrepancy(r.data);
   if(row.orderId!==id)throw new ServiceError(503);
   return row;
  }),
  operatorCodDiscrepancies:(s:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/operator/cod-discrepancies',{signal,headers:headers(s),params:{query:{...(before===undefined?{}:{before})}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=parseCodDiscrepancies(r.data);
   if(rows.length>200||rows.some((row,i)=>row.orderId>=(i===0?before??Infinity:(rows[i-1]?.orderId??Infinity))))throw new ServiceError(503);
   return rows;
  }),
 };
}

export type CodDiscrepancyReview={
 orderId:number;revision:1|2;actorId:number;requestId:string;
 action:'refer_to_finance'|'finance_acknowledge';reason:string;createdAt:string;
};
function parseCodReview(value:unknown):CodDiscrepancyReview{
 if(!value||typeof value!=='object'||Array.isArray(value))throw new ServiceError(503);
 const r=value as Record<string,unknown>;
 if(!storeId(r.orderId)||!storeId(r.actorId)||!isNonNilUuid(r.requestId)||
  !((r.revision===1&&r.action==='refer_to_finance')||(r.revision===2&&r.action==='finance_acknowledge'))||
  typeof r.reason!=='string'||r.reason.length<1||r.reason.length>1000||r.reason.trim()!==r.reason||!validDraftText(r.reason)||
  typeof r.createdAt!=='string'||!Number.isFinite(Date.parse(r.createdAt)))throw new ServiceError(503);
 return r as CodDiscrepancyReview;
}

export function codReferralOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  operatorCodDiscrepancyReviews:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/operator/cod-discrepancies/{id}/reviews',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>2)throw new ServiceError(503);
   const rows=r.data.map(parseCodReview);
   if(rows.some((v,i)=>v.orderId!==id||v.revision!==rows.length-i))throw new ServiceError(503);
   return rows;
  }),
  reviewCodDiscrepancy:(s:Session,id:number,input:{requestId:string;expectedRevision:number;action:'refer_to_finance'|'finance_acknowledge';reason:string})=>bounded(async signal=>{
   if(!storeId(id)||!isNonNilUuid(input.requestId)||!Number.isInteger(input.expectedRevision)||
    input.expectedRevision<0||input.expectedRevision>1||!input.reason.trim()||input.reason.length>1000||
    input.reason.trim()!==input.reason||!validDraftText(input.reason))throw new ServiceError(400);
   const r=await api.POST('/operator/cod-discrepancies/{id}/reviews',{signal,headers:writeHeaders(s),params:{path:{id}},
    body:{...input,expectedRevision:input.expectedRevision as 0|1}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const review=parseCodReview(r.data);
   if(review.orderId!==id||review.requestId!==input.requestId||review.revision!==input.expectedRevision+1||
    review.action!==input.action||review.reason!==input.reason)throw new ServiceError(503);
   return review;
  }),
 };
}
