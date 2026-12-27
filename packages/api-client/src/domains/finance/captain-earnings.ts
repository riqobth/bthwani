import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId,validCurrencyCode} from '../../validation/primitives';

export type CaptainPayPolicy={requestId:string;version:number;currency:string;amountMinor:number;funding:'platform';approvedAt:string};
export type CaptainPayPolicyInput={requestId:string;currency:string;amountMinor:number};
export type CaptainPendingEarning={orderId:number;assignmentRevision:number;currency:string;amountMinor:number;policyVersion:number};
export type CaptainEarningReceipt=CaptainPendingEarning & {entryId:number;confirmedAt:string};
export type OperatorCaptainEarningReceipt=CaptainEarningReceipt & {captainId:number};
export type CaptainEarnings={balances:{currency:string;confirmedMinor:number;codReservedMinor:number;availableMinor:number}[];receipts:CaptainEarningReceipt[];pending:CaptainPendingEarning[]};
export type CaptainLegacyPayCandidate={orderId:number;assignmentRevision:number;captainId:number;currency:string;stage:'assigned'|'authorized'|'picked_up'|'delivered'};
export type CaptainLegacyPayInput={requestId:string;orderId:number;assignmentRevision:number;policyVersion:number;reason:string};
export type CaptainLegacyPayResolution=CaptainLegacyPayInput & {captainId:number;resolvedAt:string};

const invalid=():never=>{throw new ServiceError(503)};
const object=(v:unknown):v is Record<string,unknown>=>record(v)&&!Array.isArray(v);
const uuid=(v:unknown):v is string=>isNonNilUuid(v)&&v===v.toLowerCase();
const reason=(v:unknown):v is string=>typeof v==='string'&&!!v&&v===v.trim()&&Array.from(v).length<=500&&!/\p{Cc}/u.test(v);
function legacyCandidate(v:unknown):CaptainLegacyPayCandidate{
 if(!object(v)||Object.keys(v).length!==5||!storeId(v.orderId)||!storeId(v.assignmentRevision)||!storeId(v.captainId)||
  !validCurrencyCode(v.currency)||typeof v.stage!=='string'||!['assigned','authorized','picked_up','delivered'].includes(v.stage))return invalid();
 return v as CaptainLegacyPayCandidate;
}
export function validCaptainLegacyPayInput(v:unknown):v is CaptainLegacyPayInput{
 return object(v)&&Object.keys(v).length===5&&uuid(v.requestId)&&storeId(v.orderId)&&storeId(v.assignmentRevision)&&storeId(v.policyVersion)&&reason(v.reason);
}
function legacyResolution(v:unknown):CaptainLegacyPayResolution{
 if(!object(v)||Object.keys(v).length!==7||!uuid(v.requestId)||!storeId(v.orderId)||!storeId(v.assignmentRevision)||
  !storeId(v.captainId)||!storeId(v.policyVersion)||!reason(v.reason)||!isTimestamp(v.resolvedAt))return invalid();
 return v as CaptainLegacyPayResolution;
}
export function validCaptainPayPolicyInput(v:unknown):v is CaptainPayPolicyInput{
 return object(v)&&Object.keys(v).length===3&&uuid(v.requestId)&&validCurrencyCode(v.currency)&&storeId(v.amountMinor);
}
function policy(v:unknown):CaptainPayPolicy{
 if(!object(v)||Object.keys(v).length!==6||!uuid(v.requestId)||!storeId(v.version)||!validCurrencyCode(v.currency)||
  !storeId(v.amountMinor)||v.funding!=='platform'||!isTimestamp(v.approvedAt))return invalid();
 return v as CaptainPayPolicy;
}
function earning(v:unknown,kind:'pending'|'receipt'|'operator'):CaptainPendingEarning{
 if(!object(v)||Object.keys(v).length!==(kind==='pending'?5:kind==='receipt'?7:8)||
  !storeId(v.orderId)||!storeId(v.assignmentRevision)||!validCurrencyCode(v.currency)||!storeId(v.amountMinor)||!storeId(v.policyVersion)||
  (kind!=='pending'&&(!storeId(v.entryId)||!isTimestamp(v.confirmedAt)))||(kind==='operator'&&!storeId(v.captainId)))return invalid();
 return v as CaptainPendingEarning;
}
function array<T>(v:unknown,parse:(item:unknown)=>T):T[]{
 if(!Array.isArray(v))return invalid();
 return v.map(parse);
}
function earnings(v:unknown):CaptainEarnings{
 if(!object(v)||Object.keys(v).length!==3)return invalid();
 const balances=array(v.balances,b=>{
  if(!object(b)||Object.keys(b).length!==4||!validCurrencyCode(b.currency)||!nonnegativeMinor(b.confirmedMinor)||
   !nonnegativeMinor(b.codReservedMinor)||!nonnegativeMinor(b.availableMinor)||b.codReservedMinor>b.confirmedMinor||
   b.availableMinor>b.confirmedMinor)return invalid();
  return b as CaptainEarnings['balances'][number];
 });
 if(new Set(balances.map(b=>b.currency)).size!==balances.length)return invalid();
 const receipts=array(v.receipts,r=>earning(r,'receipt') as CaptainEarningReceipt);
 const pending=array(v.pending,r=>earning(r,'pending'));
 if(new Set(receipts.map(r=>r.orderId)).size!==receipts.length||new Set(pending.map(r=>r.orderId)).size!==pending.length||
  pending.some(p=>receipts.some(r=>r.orderId===p.orderId)))return invalid();
 return {balances,receipts,pending};
}
export function captainEarningsOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  captainEarning:(s:Session,orderId:number)=>bounded(async signal=>{
   if(!storeId(orderId))throw new ServiceError(400);
   const r=await api.GET('/captain/earnings/{orderId}',{signal,headers:headers(s),params:{path:{orderId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=earning(r.data,'receipt') as CaptainEarningReceipt;
   if(result.orderId!==orderId)return invalid();
   return result;
  }),
  operatorCaptainEarning:(s:Session,orderId:number)=>bounded(async signal=>{
   if(!storeId(orderId))throw new ServiceError(400);
   const r=await api.GET('/operator/captain-earnings/{orderId}',{signal,headers:writeHeaders(s),params:{path:{orderId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=earning(r.data,'operator') as OperatorCaptainEarningReceipt;
   if(result.orderId!==orderId)return invalid();
   return result;
  }),
  operatorLegacyCaptainPay:(s:Session,orderId:number)=>bounded(async signal=>{
   if(!storeId(orderId))throw new ServiceError(400);
   const r=await api.GET('/operator/captain-legacy-pay/{orderId}',{signal,headers:writeHeaders(s),params:{path:{orderId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=legacyCandidate(r.data);
   if(result.orderId!==orderId)return invalid();
   return result;
  }),
  captainLegacyPay:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/captain-legacy-pay',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=array(r.data,legacyCandidate);
   if(new Set(rows.map(x=>x.orderId)).size!==rows.length)return invalid();
   return rows;
  }),
  resolveCaptainLegacyPay:(s:Session,body:CaptainLegacyPayInput)=>bounded(async signal=>{
   if(!validCaptainLegacyPayInput(body))throw new ServiceError(400);
   const r=await api.POST('/operator/captain-legacy-pay',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=legacyResolution(r.data);
   if(result.requestId!==body.requestId||result.orderId!==body.orderId||result.assignmentRevision!==body.assignmentRevision||
    result.policyVersion!==body.policyVersion||result.reason!==body.reason)return invalid();
   return result;
  }),
  captainEarnings:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/captain/earnings',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return earnings(r.data);
  }),
  operatorCaptainEarnings:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/captain-earnings',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return array(r.data,v=>earning(v,'operator') as OperatorCaptainEarningReceipt);
  }),
  captainPayPolicies:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/captain-pay-policies',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=array(r.data,policy);
   if(new Set(rows.map(p=>p.requestId)).size!==rows.length||new Set(rows.map(p=>p.version)).size!==rows.length)return invalid();
   return rows;
  }),
  approveCaptainPayPolicy:(s:Session,body:CaptainPayPolicyInput)=>bounded(async signal=>{
   if(!validCaptainPayPolicyInput(body))throw new ServiceError(400);
   const r=await api.POST('/operator/captain-pay-policies',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=policy(r.data);
   if(result.requestId!==body.requestId||result.currency!==body.currency||result.amountMinor!==body.amountMinor)return invalid();
   return result;
  }),
 };
}
