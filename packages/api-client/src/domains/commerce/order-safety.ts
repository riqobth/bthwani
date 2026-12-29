import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId,validDraftText} from '../../validation/primitives';

type S=components['schemas'];
export type ParticipantOrderSafety=S['ParticipantOrderSafety'];
export type OperatorOrderSafety=S['OperatorOrderSafety'];
export type OrderSafetyReceipt=S['OrderSafetyReceipt'];
export type OrderSafetyCommandInput=S['OrderSafetyCommandInput'];
export type OrderSafetyEscalation=S['OrderSafetyEscalation'];
export type OrderSafetyQueue=S['OrderSafetyQueue'];
export type OrderSafetyResolutionInput=S['OrderSafetyResolutionInput'];
const invalid=():never=>{throw new ServiceError(503)};
const id=(n:number)=>{if(!storeId(n))throw new ServiceError(400)};
const key=(v:unknown)=>isNonNilUuid(v)&&v===String(v).toLowerCase();
const reason=(v:unknown)=>typeof v==='string'&&v.length>0&&v===v.trim()&&Array.from(v).length<=1000&&validDraftText(v);
function receipt(v:unknown,order:number):OrderSafetyReceipt {
 if(!record(v)||Object.keys(v).length!==8||v.orderId!==order||!storeId(v.version)||!storeId(v.actorId)||
  !storeId(v.orderRevision)||!key(v.requestId)||!['hold','release'].includes(String(v.action))||!reason(v.reason)||!isTimestamp(v.createdAt))return invalid();
 return v as OrderSafetyReceipt;
}
function escalation(v:unknown):OrderSafetyEscalation{
 if(!record(v)||Object.keys(v).length!==10||!storeId(v.id)||!storeId(v.orderId)||!storeId(v.version)||
  !reason(v.reason)||!isTimestamp(v.createdAt)||typeof v.active!=='boolean')return invalid();
 if(v.state==='open'){if(v.resolvedAt!==null||v.resolvedBy!==null||v.resolution!==null)return invalid()}
 else if(v.state==='resolved'){if(!isTimestamp(v.resolvedAt)||!storeId(v.resolvedBy)||!reason(v.resolution))return invalid()}
 else return invalid();
 return v as OrderSafetyEscalation;
}
export function orderSafetyOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  participantOrderSafetyBatch:(s:Session,orders:readonly number[])=>bounded(async signal=>{
   if(!Array.isArray(orders)||orders.length<1||orders.length>50||new Set(orders).size!==orders.length||orders.some(n=>!storeId(n)))throw new ServiceError(400);
   const r=await api.POST('/me/order-safety/status',{signal,cache:'no-store',headers:writeHeaders(s),body:{orderIds:[...orders]}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==1||!Array.isArray(v.items)||v.items.length!==orders.length)return invalid();
   return v.items.map((item:unknown,i:number)=>{
    if(!record(item)||Object.keys(item).length!==2||item.orderId!==orders[i]||typeof item.active!=='boolean')return invalid();
    return item as ParticipantOrderSafety;
   });
  }),
  participantOrderSafety:(s:Session,order:number)=>bounded(async signal=>{
   id(order);const r=await api.GET('/orders/{id}/safety/status',{signal,cache:'no-store',headers:headers(s),params:{path:{id:order}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==2||v.orderId!==order||typeof v.active!=='boolean')return invalid();
   return v as ParticipantOrderSafety;
  }),
  operatorOrderSafety:(s:Session,order:number)=>bounded(async signal=>{
   id(order);const r=await api.GET('/operator/orders/{id}/safety',{signal,cache:'no-store',headers:writeHeaders(s),params:{path:{id:order}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==5||v.orderId!==order||typeof v.active!=='boolean'||typeof v.reviewed!=='boolean'||
    !nonnegativeMinor(v.version))return invalid();
   if(v.version===0){if(v.receipt!==null||v.active||v.reviewed)return invalid()}
   else {const c=receipt(v.receipt,order);if(c.version!==v.version||v.active!==(c.action==='hold')||(!v.active&&v.reviewed))return invalid()}
   return v as OperatorOrderSafety;
  }),
  commandOperatorOrderSafety:(s:Session,order:number,b:OrderSafetyCommandInput)=>bounded(async signal=>{
   id(order);if(Object.keys(b).length!==4||!key(b.requestId)||!nonnegativeMinor(b.expectedVersion)||
    b.expectedVersion>=Number.MAX_SAFE_INTEGER||!['hold','release'].includes(b.action)||!reason(b.reason))throw new ServiceError(400);
   const r=await api.POST('/operator/orders/{id}/safety',{signal,headers:writeHeaders(s),params:{path:{id:order}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=receipt(r.data,order);
   if(c.version!==b.expectedVersion+1||c.requestId!==b.requestId||c.action!==b.action||c.reason!==b.reason)return invalid();
   return c;
  }),
  listOperatorOrderSafety:(s:Session,state:'open'|'resolved'|'all'='open',before?:number)=>bounded(async signal=>{
   if(!['open','resolved','all'].includes(state))throw new ServiceError(400);if(before!==undefined)id(before);
   const r=await api.GET('/operator/order-safety',{signal,cache:'no-store',headers:writeHeaders(s),params:{query:{state,before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==2||!Array.isArray(v.items)||v.items.length>20||typeof v.more!=='boolean'||(v.more&&v.items.length!==20))return invalid();
   const items=v.items.map(escalation);
   if(items.some((x,i)=>(before!==undefined&&x.id>=before)||(i>0&&(items[i-1]?.id??0)<=x.id)||(state!=='all'&&x.state!==state)))return invalid();
   return {items,more:v.more};
  }),
  readOperatorOrderSafety:(s:Session,hold:number)=>bounded(async signal=>{
   id(hold);const r=await api.GET('/operator/order-safety/{id}',{signal,cache:'no-store',headers:writeHeaders(s),params:{path:{id:hold}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=escalation(r.data);if(v.id!==hold)return invalid();return v;
  }),
  resolveOperatorOrderSafety:(s:Session,hold:number,b:OrderSafetyResolutionInput)=>bounded(async signal=>{
   id(hold);if(Object.keys(b).length!==2||!key(b.requestId)||!reason(b.reason))throw new ServiceError(400);
   const r=await api.POST('/operator/order-safety/{id}/resolve',{signal,headers:writeHeaders(s),params:{path:{id:hold}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=escalation(r.data);if(v.id!==hold||v.state!=='resolved'||v.resolution!==b.reason)return invalid();return v;
  }),
 };
}
