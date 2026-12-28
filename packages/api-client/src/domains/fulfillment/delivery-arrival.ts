import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {record,storeId,validDraftText} from '../../validation/primitives';

export type DeliveryArrival=components['schemas']['DeliveryArrival'];
export type DeliveryArrivalActor='customer'|'captain'|'operator';
function parseArrival(value:unknown,id?:number):DeliveryArrival {
 if(!record(value)||Object.keys(value).length!==12||!storeId(value.orderId)||(id!==undefined&&value.orderId!==id))throw new ServiceError(503);
 const date=(v:unknown):v is string=>typeof v==='string'&&Number.isFinite(Date.parse(v));
 const mode=(v:unknown)=>v==='sound'||v==='vibrate'||v==='silent';
 if(!date(value.arrivedAt)||!date(value.reminderAt)||!date(value.deadlineAt)||!date(value.serverNow)||
  Date.parse(value.reminderAt)-Date.parse(value.arrivedAt)!==120000||
  Date.parse(value.deadlineAt)-Date.parse(value.arrivedAt)!==300000||
  !(value.acknowledgedAt===null||date(value.acknowledgedAt)&&Date.parse(value.acknowledgedAt)>=Date.parse(value.arrivedAt))||
  !(value.resolvedAt===null||date(value.resolvedAt)&&Date.parse(value.resolvedAt)>=Date.parse(value.deadlineAt))||
  !mode(value.alertMode)||!mode(value.reminderMode)||typeof value.escalationDue!=='boolean'||
  !(value.contactCaseId===null||storeId(value.contactCaseId))||
  !(value.resolution===null||typeof value.resolution==='string'&&value.resolution.length>0&&value.resolution.length<=1000))throw new ServiceError(503);
 return value as DeliveryArrival;
}
export function deliveryArrivalOperations({api,headers,bounded}:ClientContext) {
 const valid=(id:number)=>{if(!storeId(id))throw new ServiceError(400)};
 return {
  deliveryArrival:(s:Session,id:number,actor:DeliveryArrivalActor)=>bounded(async signal=>{
   valid(id);if(!['customer','captain','operator'].includes(actor))throw new ServiceError(400);
   const r=await api.GET('/delivery-arrivals/{id}',{signal,headers:headers(s),params:{path:{id},query:{actor}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseArrival(r.data,id);
  }),
  beginDeliveryArrival:(s:Session,id:number)=>bounded(async signal=>{
   valid(id);const r=await api.POST('/delivery-arrivals/{id}/challenge',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const d=r.data;
   if(!record(d)||Object.keys(d).length!==2||typeof d.challengeId!=='string'||
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(d.challengeId)||
    typeof d.expiresAt!=='string'||!Number.isFinite(Date.parse(d.expiresAt)))throw new ServiceError(503);
   return d;
  }),
  recordDeliveryArrival:(s:Session,id:number,challengeId:string,latitude:number,longitude:number)=>bounded(async signal=>{
   valid(id);if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(challengeId)||!Number.isFinite(latitude)||!Number.isFinite(longitude)||Math.abs(latitude)>90||Math.abs(longitude)>180)throw new ServiceError(400);
   const r=await api.POST('/delivery-arrivals/{id}',{signal,headers:headers(s),params:{path:{id}},body:{challengeId,latitude,longitude}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseArrival(r.data,id);
  }),
  acknowledgeDeliveryArrival:(s:Session,id:number)=>bounded(async signal=>{
   valid(id);const r=await api.POST('/delivery-arrivals/{id}/acknowledge',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseArrival(r.data,id);
  }),
  contactDeliveryArrival:(s:Session,id:number,requestId:string,message:string)=>bounded(async signal=>{
   valid(id);if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(requestId)||
    !message||message!==message.trim()||Array.from(message).length>1000||!validDraftText(message))throw new ServiceError(400);
   const r=await api.POST('/delivery-arrivals/{id}/contact',{signal,headers:headers(s),params:{path:{id}},body:{requestId,message}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseArrival(r.data,id);
  }),
  resolveDeliveryArrival:(s:Session,id:number,resolution:string)=>bounded(async signal=>{
   valid(id);if(!resolution||resolution!==resolution.trim()||Array.from(resolution).length>1000||!validDraftText(resolution))throw new ServiceError(400);
   const r=await api.POST('/delivery-arrivals/{id}/resolve',{signal,headers:headers(s),params:{path:{id}},body:{resolution}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseArrival(r.data,id);
  }),
  deliveryArrivalEscalations:(s:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined)valid(before);
   const r=await api.GET('/operator/delivery-arrivals',{signal,headers:headers(s),params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const d=r.data;
   if(!record(d)||Object.keys(d).length!==2||!Array.isArray(d.items)||d.items.length>50||typeof d.more!=='boolean')throw new ServiceError(503);
   const items=d.items.map(v=>parseArrival(v));
   let previous=before??Number.MAX_SAFE_INTEGER;
   for(const item of items){if(!item.escalationDue||item.orderId>=previous)throw new ServiceError(503);previous=item.orderId;}
   return {items,more:d.more};
  })
 };
}
