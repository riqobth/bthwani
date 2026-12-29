import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId,trimmedText} from '../../validation/primitives';

type Schemas=components['schemas'];
export type OrderAttentionPolicy=Schemas['OrderAttentionPolicy'];
export type OrderAttentionStatus=Schemas['OrderAttentionStatus'];
export type PublishOrderAttentionPolicyInput=Schemas['PublishOrderAttentionPolicyInput'];
export type OrderAttentionNotification=Schemas['OrderAttentionNotification'];
export type OrderAttentionNotificationPage=Schemas['OrderAttentionNotificationPage'];
export type OrderAttentionEscalation=Schemas['OrderAttentionEscalation'];
export type OrderAttentionEscalationPage=Schemas['OrderAttentionEscalationPage'];
export type OrderAttentionResolutionInput=Schemas['OrderAttentionResolutionInput'];

const invalid=():never=>{throw new ServiceError(503)};
const seconds=(v:unknown):v is number=>typeof v==='number'&&Number.isInteger(v)&&v>=60&&v<=2592000;
function rules(v:Record<string,unknown>){
 return seconds(v.reminderSeconds)&&seconds(v.acceptEscalationSeconds)&&seconds(v.pickupEscalationSeconds)&&
  v.reminderSeconds<v.acceptEscalationSeconds;
}
function policy(v:unknown):OrderAttentionPolicy|null{
 if(v===null)return null;
 if(!record(v)||Object.keys(v).length!==5||!storeId(v.version)||!rules(v)||!isTimestamp(v.publishedAt))return invalid();
 return v as OrderAttentionPolicy;
}
function notification(v:unknown):OrderAttentionNotification{
 if(!record(v)||Object.keys(v).length!==8||!storeId(v.id)||!storeId(v.orderId)||!storeId(v.storeId)||
  !['store_reminder','pickup_ready'].includes(String(v.kind))||
  !(storeId(v.policyVersion)||(v.policyVersion===null&&v.kind==='pickup_ready'))||
  !isTimestamp(v.dueAt)||!isTimestamp(v.createdAt)||typeof v.read!=='boolean')return invalid();
 return v as OrderAttentionNotification;
}
function escalation(v:unknown):OrderAttentionEscalation{
 if(!record(v)||Object.keys(v).length!==12||!storeId(v.id)||!storeId(v.orderId)||!storeId(v.storeId)||
  !['accept_escalation','pickup_escalation'].includes(String(v.kind))||!storeId(v.policyVersion)||
  !isTimestamp(v.dueAt)||!isTimestamp(v.createdAt)||typeof v.active!=='boolean')return invalid();
 if(v.state==='open'){
  if(v.resolvedAt!==null||v.resolvedBy!==null||v.reason!==null)return invalid();
 }else if(v.state==='resolved'){
  if(v.active||!isTimestamp(v.resolvedAt)||!storeId(v.resolvedBy)||typeof v.reason!=='string'||!v.reason)return invalid();
 }else return invalid();
 return v as OrderAttentionEscalation;
}
function page<T extends {id:number}>(v:unknown,parse:(v:unknown)=>T,before?:number){
 if(!record(v)||Object.keys(v).length!==2||!Array.isArray(v.items)||v.items.length>20||
  typeof v.more!=='boolean'||(v.more&&v.items.length!==20))return invalid();
 const items=v.items.map(parse);
 if(items.some((x,i)=>(before!==undefined&&x.id>=before)||(i>0&&(items[i-1]?.id??0)<=x.id)))return invalid();
 return {items,more:v.more};
}
function idCheck(id:number){if(!storeId(id))throw new ServiceError(400)}
function beforeCheck(before?:number){if(before!==undefined)idCheck(before)}
function keyCheck(key:string){if(!isNonNilUuid(key)||key!==key.toLowerCase())throw new ServiceError(400)}
export function orderAttentionOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  operatorOrderAttentionStatus:(s:Session,id:number)=>bounded(async signal=>{
   idCheck(id);
   const r=await api.GET('/operator/orders/{id}/attention-status',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==7||v.orderId!==id||!(v.policyVersion===null||storeId(v.policyVersion))||
    !['eligibleAt','pickupReadyAt','reminderDueAt','acceptEscalationDueAt','pickupEscalationDueAt'].every(k=>v[k]===null||isTimestamp(v[k]))||
    (v.policyVersion===null&&[v.reminderDueAt,v.acceptEscalationDueAt,v.pickupEscalationDueAt].some(x=>x!==null)))return invalid();
   return v as OrderAttentionStatus;
  }),
  operatorOrderAttentionPolicy:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/commerce/order-attention-policy',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return policy(r.data);
  }),
  publishOperatorOrderAttentionPolicy:(s:Session,b:PublishOrderAttentionPolicyInput)=>bounded(async signal=>{
   keyCheck(b.requestId);
   if(Object.keys(b).length!==5||!nonnegativeMinor(b.expectedVersion)||b.expectedVersion>=Number.MAX_SAFE_INTEGER||!rules(b))throw new ServiceError(400);
   const r=await api.POST('/operator/commerce/order-attention-policy',{signal,headers:writeHeaders(s),body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=policy(r.data);
   if(!p||p.version<=b.expectedVersion||p.reminderSeconds!==b.reminderSeconds||
    p.acceptEscalationSeconds!==b.acceptEscalationSeconds||p.pickupEscalationSeconds!==b.pickupEscalationSeconds)return invalid();
   return p;
  }),
  listCustomerOrderAttentionNotifications:(s:Session,before?:number)=>bounded(async signal=>{
   beforeCheck(before);
   const r=await api.GET('/me/order-attention-notifications',{signal,headers:headers(s),params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=page(r.data,notification,before);
   if(p.items.some(x=>x.kind!=='pickup_ready'))return invalid();
   return p;
  }),
  listMerchantOrderAttentionNotifications:(s:Session,storeIdValue:number,before?:number)=>bounded(async signal=>{
   idCheck(storeIdValue);beforeCheck(before);
   const r=await api.GET('/stores/{storeId}/order-attention-notifications',{signal,headers:writeHeaders(s),
    params:{path:{storeId:storeIdValue},query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=page(r.data,notification,before);
   if(p.items.some(x=>x.kind!=='store_reminder'||x.storeId!==storeIdValue))return invalid();
   return p;
  }),
  readCustomerOrderAttentionNotification:(s:Session,id:number)=>bounded(async signal=>{
   idCheck(id);
   const r=await api.POST('/me/order-attention-notifications/{id}/read',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const n=notification(r.data);
   if(n.id!==id||n.kind!=='pickup_ready'||!n.read)return invalid();
   return n;
  }),
  readMerchantOrderAttentionNotification:(s:Session,storeIdValue:number,id:number)=>bounded(async signal=>{
   idCheck(storeIdValue);idCheck(id);
   const r=await api.POST('/stores/{storeId}/order-attention-notifications/{id}/read',
    {signal,headers:writeHeaders(s),params:{path:{storeId:storeIdValue,id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const n=notification(r.data);
   if(n.id!==id||n.storeId!==storeIdValue||n.kind!=='store_reminder'||!n.read)return invalid();
   return n;
  }),
  listOperatorOrderAttention:(s:Session,state:'open'|'resolved'|'all'='open',before?:number)=>bounded(async signal=>{
   beforeCheck(before);
   if(!['open','resolved','all'].includes(state))throw new ServiceError(400);
   const r=await api.GET('/operator/order-attention',{signal,headers:writeHeaders(s),params:{query:{before,state}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=page(r.data,escalation,before);
   if(p.items.some(x=>state!=='all'&&x.state!==state))return invalid();
   return p;
  }),
  readOperatorOrderAttention:(s:Session,id:number)=>bounded(async signal=>{
   idCheck(id);
   const r=await api.GET('/operator/order-attention/{id}',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const e=escalation(r.data);if(e.id!==id)return invalid();return e;
  }),
  resolveOperatorOrderAttention:(s:Session,id:number,b:OrderAttentionResolutionInput)=>bounded(async signal=>{
   idCheck(id);keyCheck(b.requestId);trimmedText(b.reason,1000,400);
   if(Object.keys(b).length!==2)throw new ServiceError(400);
   const r=await api.POST('/operator/order-attention/{id}/resolve',
    {signal,headers:writeHeaders(s),params:{path:{id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const e=escalation(r.data);
   if(e.id!==id||e.state!=='resolved'||e.reason!==b.reason)return invalid();
   return e;
  }),
 };
}
