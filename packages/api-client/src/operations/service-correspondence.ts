import type {ClientContext} from '../client-context';
import type {Session} from '../contracts';
import type {components} from '../generated/api.generated';
import {ServiceError} from '../service-error';
import {isNonNilUuid,isTimestamp,record,storeId} from '../validation/primitives';
import {validOrderMessageBody} from './messages';

type Schemas=components['schemas'];
export type ServiceCorrespondenceMessage=Schemas['ServiceCorrespondenceMessage'];
export type ServiceCorrespondencePage=Schemas['ServiceCorrespondencePage'];
export type SendServiceCorrespondenceInput=Schemas['SendServiceCorrespondenceInput'];

const invalid=():never=>{throw new ServiceError(503)};
const bad=():never=>{throw new ServiceError(400)};
const object=(v:unknown,n:number):v is Record<string,unknown>=>record(v)&&!Array.isArray(v)&&Object.keys(v).length===n;
function message(v:unknown,id:number):ServiceCorrespondenceMessage{
 if(!object(v,5)||!storeId(v.id)||v.serviceRequestId!==id||
  (v.role!=='customer'&&v.role!=='operator')||!isTimestamp(v.sentAt))return invalid();
 if(typeof v.body!=='string'||!validOrderMessageBody(v.body))return invalid();
 return v as ServiceCorrespondenceMessage;
}
function page(v:unknown,id:number,before?:number):ServiceCorrespondencePage{
 if(!object(v,2)||!Array.isArray(v.items)||v.items.length>50||typeof v.more!=='boolean'||
  (v.more&&v.items.length!==50))return invalid();
 const items=v.items.map(x=>message(x,id));
 if(items.some((x,i)=>(before!==undefined&&x.id>=before)||(i>0&&(items[i-1]?.id??0)<=x.id)))return invalid();
 return {items,more:v.more};
}
function identifier(v:unknown){if(!storeId(v))bad()}
function input(v:SendServiceCorrespondenceInput){
 if(!object(v,2)||!isNonNilUuid(v.requestId)||v.requestId!==v.requestId.toLowerCase())bad();
 if(typeof v.body!=='string'||!validOrderMessageBody(v.body))bad();
}
export function serviceCorrespondenceOperations({api,headers,writeHeaders,bounded}:ClientContext){
 const result=(r:{response:Response;data?:unknown}):unknown=>{
  if(!r.response.ok)throw new ServiceError(r.response.status);
  return r.data;
 };
 return {
  listCustomerServiceCorrespondence:(s:Session,id:number,before?:number)=>bounded(async signal=>{
   identifier(id);if(before!==undefined)identifier(before);
   return page(result(await api.GET('/logistics/service-requests/{id}/correspondence/messages',{
    signal,headers:headers(s),params:{path:{id},query:before===undefined?{}:{before}},
   })),id,before);
  }),
  listOperatorServiceCorrespondence:(s:Session,id:number,before?:number)=>bounded(async signal=>{
   identifier(id);if(before!==undefined)identifier(before);
   return page(result(await api.GET('/operator/logistics/service-requests/{id}/correspondence/messages',{
    signal,headers:writeHeaders(s),params:{path:{id},query:before===undefined?{}:{before}},
   })),id,before);
  }),
  sendCustomerServiceCorrespondence:(s:Session,id:number,body:SendServiceCorrespondenceInput)=>bounded(async signal=>{
   identifier(id);input(body);
   const m=message(result(await api.POST('/logistics/service-requests/{id}/correspondence/messages',{
    signal,headers:writeHeaders(s),params:{path:{id}},body,
   })),id);
   if(m.role!=='customer'||m.body!==body.body)return invalid();
   return m;
  }),
  sendOperatorServiceCorrespondence:(s:Session,id:number,body:SendServiceCorrespondenceInput)=>bounded(async signal=>{
   identifier(id);input(body);
   const m=message(result(await api.POST('/operator/logistics/service-requests/{id}/correspondence/messages',{
    signal,headers:writeHeaders(s),params:{path:{id}},body,
   })),id);
   if(m.role!=='operator'||m.body!==body.body)return invalid();
   return m;
  }),
 };
}
