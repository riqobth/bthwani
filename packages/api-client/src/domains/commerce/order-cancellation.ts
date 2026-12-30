import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId} from '../../validation/primitives';

type Schemas=components['schemas'];
export type CancellationPolicy=Schemas['CancellationPolicy'];
export type PublishCancellationPolicyInput=Schemas['PublishCancellationPolicyInput'];
export type OrderCancellationPreview=Schemas['OrderCancellationPreview'];
export type OrderCancellationPolicySnapshot=Schemas['OrderCancellationPolicySnapshot'];
const fields=['customerPending','customerAccepted','customerReady','merchantRejectPending'] as const;
const invalid=():never=>{throw new ServiceError(503)};
const choices=(v:Record<string,unknown>)=>fields.every(k=>typeof v[k]==='boolean');
function policy(v:unknown):CancellationPolicy|null{
 if(v===null)return null;
 if(!record(v)||Object.keys(v).length!==6||!storeId(v.version)||!choices(v)||!isTimestamp(v.publishedAt))return invalid();
 return v as CancellationPolicy;
}
function preview(v:unknown,id:number):OrderCancellationPreview{
 if(!record(v)||Object.keys(v).length!==6||v.orderId!==id||typeof v.revision!=='string'||
  !/^[1-9][0-9]{0,18}$/.test(v.revision)||BigInt(v.revision)>9223372036854775807n||
  !(v.policyVersion===null||storeId(v.policyVersion))||typeof v.allowed!=='boolean')return invalid();
 if(v.allowed){
  if(v.reason!=='allowed'||v.policyVersion===null||(v.effect!=='unpaid'&&v.effect!=='release_hold'))return invalid();
 }else if(v.reason==='financial_review'){
  if(v.effect!=='review')return invalid();
 }else if(!['unconfigured','policy','phase','custody'].includes(String(v.reason))||v.effect!==null)return invalid();
 return v as OrderCancellationPreview;
}
function checkId(id:number){if(!storeId(id))throw new ServiceError(400)}
export function orderCancellationOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  operatorOrderCancellationPolicy:(s:Session,id:number)=>bounded(async signal=>{
   checkId(id);
   const r=await api.GET('/operator/orders/{id}/cancellation-policy',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==2||v.orderId!==id)return invalid();
   return {orderId:id,policy:policy(v.policy)} satisfies OrderCancellationPolicySnapshot;
  }),
  operatorCancellationPolicy:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/commerce/cancellation-policy',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);return policy(r.data);
  }),
  publishOperatorCancellationPolicy:(s:Session,b:PublishCancellationPolicyInput)=>bounded(async signal=>{
   if(!record(b)||Object.keys(b).length!==6||!isNonNilUuid(b.requestId)||b.requestId!==b.requestId.toLowerCase()||
    !nonnegativeMinor(b.expectedVersion)||b.expectedVersion>=Number.MAX_SAFE_INTEGER||!choices(b))throw new ServiceError(400);
   const r=await api.POST('/operator/commerce/cancellation-policy',{signal,headers:writeHeaders(s),body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=policy(r.data);
   if(!p||p.version<=b.expectedVersion||fields.some(k=>p[k]!==b[k]))return invalid();
   return p;
  }),
  customerOrderCancellationPreview:(s:Session,id:number)=>bounded(async signal=>{
   checkId(id);
   const r=await api.GET('/orders/{id}/cancellation/preview',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return preview(r.data,id);
  }),
  merchantOrderCancellationPreview:(s:Session,store:number,id:number)=>bounded(async signal=>{
   checkId(store);checkId(id);
   const r=await api.GET('/stores/{id}/orders/{orderId}/cancellation/preview',
    {signal,headers:writeHeaders(s),params:{path:{id:store,orderId:id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return preview(r.data,id);
  }),
 };
}
