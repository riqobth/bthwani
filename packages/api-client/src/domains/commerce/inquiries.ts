import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId} from '../../validation/primitives';
import {validOrderMessageBody} from './messages';

export type InquiryMessage={id:number;role:'customer'|'merchant';body:string;sentAt:string;itemId?:number;itemTitle?:string};
export type InquiryPage={inquiryId:number|null;items:InquiryMessage[];more:boolean};
export type InquiryInbox={items:{id:number;latestId:number;body:string;sentAt:string;unread:boolean}[];more:boolean};
export type InquiryCommand={requestId:string;body:string;itemId?:number};
function message(v:unknown):InquiryMessage{
 if(!record(v)||!storeId(v.id)||(v.role!=='customer'&&v.role!=='merchant')||typeof v.body!=='string'||
  !validOrderMessageBody(v.body)||typeof v.sentAt!=='string'||!Number.isFinite(Date.parse(v.sentAt))||
  !((v.itemId===undefined&&v.itemTitle===undefined)||(storeId(v.itemId)&&typeof v.itemTitle==='string'&&v.itemTitle.length>0&&v.itemTitle.length<=200)))throw new ServiceError(503);
 return v as InquiryMessage;
}
export function inquiryOperations({api,writeHeaders,bounded}:ClientContext){
 function scope(store:number,thread?:number,before?:number){
  if(!storeId(store)||(thread!==undefined&&!storeId(thread))||(before!==undefined&&!storeId(before)))throw new ServiceError(400);
 }
 return {
  inquiryPage:(session:Session,store:number,thread?:number,before?:number)=>bounded(async(signal):Promise<InquiryPage>=>{
   scope(store,thread,before);const headers=writeHeaders(session),query=before===undefined?{}:{before};
   const r=thread===undefined?await api.GET('/stores/{id}/my-inquiry',{signal,headers,params:{path:{id:store},query}}):
    await api.GET('/stores/{id}/inquiries/{inquiryId}',{signal,headers,params:{path:{id:store,inquiryId:thread},query}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||!(v.inquiryId===null||storeId(v.inquiryId))||!Array.isArray(v.items)||v.items.length>50||
    typeof v.more!=='boolean'||(v.more&&v.items.length!==50)||(v.inquiryId===null&&v.items.length))throw new ServiceError(503);
   const items=v.items.map(message);
   if(items.some((m,i)=>(before!==undefined&&m.id>=before)||(i>0&&items[i-1]!.id<=m.id)))throw new ServiceError(503);
   return {inquiryId:v.inquiryId,items,more:v.more};
  }),
  sendInquiry:(session:Session,store:number,thread:number|undefined,body:InquiryCommand)=>bounded(async(signal)=>{
   scope(store,thread,body.itemId);if(!validOrderMessageBody(body.body))throw new ServiceError(400);
   const headers=writeHeaders(session);
   const r=thread===undefined?await api.POST('/stores/{id}/my-inquiry',{signal,headers,params:{path:{id:store}},body}):
    await api.POST('/stores/{id}/inquiries/{inquiryId}',{signal,headers,params:{path:{id:store,inquiryId:thread}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);return message(r.data);
  }),
  markInquiryRead:(session:Session,store:number,thread:number|undefined,throughId:number)=>bounded(async(signal)=>{
   scope(store,thread,throughId);const headers=writeHeaders(session),body={throughId};
   const r=thread===undefined?await api.POST('/stores/{id}/my-inquiry/read',{signal,headers,params:{path:{id:store}},body}):
    await api.POST('/stores/{id}/inquiries/{inquiryId}/read',{signal,headers,params:{path:{id:store,inquiryId:thread}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(r.data?.throughId!==throughId)throw new ServiceError(503);
  }),
  inquiryInbox:(session:Session,store:number,before?:number)=>bounded(async(signal):Promise<InquiryInbox>=>{
   scope(store,undefined,before);const r=await api.GET('/stores/{id}/inquiries',{signal,headers:writeHeaders(session),params:{path:{id:store},query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||!Array.isArray(v.items)||v.items.length>50||typeof v.more!=='boolean'||(v.more&&v.items.length!==50))throw new ServiceError(503);
   const items=v.items.map((i:unknown)=>{
    if(!record(i)||!storeId(i.id)||!storeId(i.latestId)||typeof i.body!=='string'||!validOrderMessageBody(i.body)||
     typeof i.sentAt!=='string'||!Number.isFinite(Date.parse(i.sentAt))||typeof i.unread!=='boolean')throw new ServiceError(503);
    return {id:i.id,latestId:i.latestId,body:i.body,sentAt:i.sentAt,unread:i.unread};
   });
   if(items.some((m,i)=>(before!==undefined&&m.id>=before)||(i>0&&items[i-1]!.id<=m.id)))throw new ServiceError(503);
   return {items,more:v.more};
  })
 };
}
