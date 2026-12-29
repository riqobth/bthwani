import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId} from '../../validation/primitives';
import {validOrderMessageBody,validOrderAudio,validOrderDocument,validConversationVisual,type ConversationVisual,type OrderAudio,type OrderDocument} from './messages';

export type InquiryMessage={id:number;role:'customer'|'merchant';body:string;sentAt:string;itemId?:number;itemTitle?:string;audio?:true;document?:true;image?:true;video?:true};
export type InquiryPage={inquiryId:number|null;items:InquiryMessage[];more:boolean};
export type StoreConversations={items:{id:number;latestId:number;body:string;sentAt:string;unread:boolean;kind:'inquiry'|'order'}[];more:boolean};
export type InquiryCommand={requestId:string;body:string;itemId?:number;audio?:OrderAudio;document?:OrderDocument;visual?:ConversationVisual};
function message(v:unknown):InquiryMessage{
 if(!record(v)||!storeId(v.id)||(v.role!=='customer'&&v.role!=='merchant')||typeof v.body!=='string'||
  (v.audio!==undefined&&v.audio!==true)||(v.document!==undefined&&v.document!==true)||(v.image!==undefined&&v.image!==true)||(v.video!==undefined&&v.video!==true)||
  [v.audio,v.document,v.image,v.video].filter(x=>x===true).length>1||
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
   if(items.some((m,i)=>{const previous=items[i-1];return (before!==undefined&&m.id>=before)||!!previous&&previous.id<=m.id}))throw new ServiceError(503);
   return {inquiryId:v.inquiryId,items,more:v.more};
  }),
  sendInquiry:(session:Session,store:number,thread:number|undefined,body:InquiryCommand)=>bounded(async(signal)=>{
   scope(store,thread,body.itemId);
   if(!validOrderMessageBody(body.body)||[body.audio,body.document,body.visual].filter(Boolean).length>1||
    (body.visual&&(!validConversationVisual(body.visual)||body.body!==(body.visual.mediaType==='video/mp4'?'فيديو مسجل':'صورة')))||
    (body.audio&&(!validOrderAudio(body.audio)||body.body!=='رسالة صوتية'))||
    (body.document&&(!validOrderDocument(body.document)||body.body!=='مستند PDF')))throw new ServiceError(400);
   const {audio,document,visual,...text}=body;
   const input={...text,...(audio?{audioType:audio.mediaType,audioBase64:audio.base64}:{}),
    ...(document?{documentBase64:document.base64}:{}),
    ...(visual?{visualType:visual.mediaType,visualBase64:visual.base64}:{})};
   const headers=writeHeaders(session);
   const r=thread===undefined?await api.POST('/stores/{id}/my-inquiry',{signal,headers,params:{path:{id:store}},body:input}):
    await api.POST('/stores/{id}/inquiries/{inquiryId}',{signal,headers,params:{path:{id:store,inquiryId:thread}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=message(r.data);
   if(result.role!==(thread===undefined?'customer':'merchant')||result.body!==body.body||
    !!result.audio!==!!audio||!!result.document!==!!document||
    !!result.image!==!!(visual&&visual.mediaType!=='video/mp4')||!!result.video!==!!(visual&&visual.mediaType==='video/mp4')||result.itemId!==body.itemId)throw new ServiceError(503);
   return result;
  },body.visual?.mediaType==='video/mp4'?22000:10000),
  inquiryAttachment:(session:Session,store:number,thread:number|undefined,messageId:number,kind:'audio'|'document'|'image'|'video')=>bounded(async(signal)=>{
   scope(store,thread,messageId);const headers=writeHeaders(session);
   const r=thread===undefined?
    await api.GET('/stores/{id}/my-inquiry/messages/{messageId}/{media}',{signal,headers,params:{path:{id:store,messageId,media:kind}}}):
    await api.GET('/stores/{id}/inquiries/{inquiryId}/messages/{messageId}/{media}',{signal,headers,params:{path:{id:store,inquiryId:thread,messageId,media:kind}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==2)throw new ServiceError(503);
   if(kind==='image'||kind==='video'){
    if(!validConversationVisual(v)||(kind==='video')!==(v.mediaType==='video/mp4'))throw new ServiceError(503);
    return {kind:"visual" as const,value:v};
   }
   if(kind==='document'){
    const document={base64:v.base64};
    if(v.mediaType!=='application/pdf'||!validOrderDocument(document))throw new ServiceError(503);
    return {kind:"document" as const,value:document};
   }
   const audio={mediaType:v.mediaType,base64:v.base64};
   if(!validOrderAudio(audio))throw new ServiceError(503);
   return {kind:"audio" as const,value:audio};
  }),
  markInquiryRead:(session:Session,store:number,thread:number|undefined,throughId:number)=>bounded(async(signal)=>{
   scope(store,thread,throughId);const headers=writeHeaders(session),body={throughId};
   const r=thread===undefined?await api.POST('/stores/{id}/my-inquiry/read',{signal,headers,params:{path:{id:store}},body}):
    await api.POST('/stores/{id}/inquiries/{inquiryId}/read',{signal,headers,params:{path:{id:store,inquiryId:thread}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(r.data?.throughId!==throughId)throw new ServiceError(503);
  }),
  storeConversations:(session:Session,store:number,before?:number)=>bounded(async(signal):Promise<StoreConversations>=>{
   scope(store,undefined,before);const r=await api.GET('/stores/{id}/conversations',{signal,headers:writeHeaders(session),params:{path:{id:store},query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||!Array.isArray(v.items)||v.items.length>50||typeof v.more!=='boolean'||(v.more&&v.items.length!==50))throw new ServiceError(503);
   const items=v.items.map((i:unknown)=>{
    if(!record(i)||(i.kind!=='inquiry'&&i.kind!=='order')||!storeId(i.id)||!storeId(i.latestId)||
     typeof i.body!=='string'||!validOrderMessageBody(i.body)||typeof i.sentAt!=='string'||
     !Number.isFinite(Date.parse(i.sentAt))||typeof i.unread!=='boolean')throw new ServiceError(503);
    return {kind:i.kind as 'inquiry'|'order',id:i.id,latestId:i.latestId,body:i.body,sentAt:i.sentAt,unread:i.unread};
   });
   if(items.some((m,i)=>{const previous=items[i-1];return (before!==undefined&&m.latestId>=before)||!!previous&&previous.latestId<=m.latestId}))throw new ServiceError(503);
   return {items,more:v.more};
  })
 };
}
