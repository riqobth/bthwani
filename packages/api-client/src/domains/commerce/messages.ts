import type { ClientContext } from '../../client-context';
import type {Session} from '../identity/contracts';
import { ServiceError } from '../../service-error';
import { record,storeId } from '../../validation/primitives';

export type OrderAudio={mediaType:'audio/mp4'|'audio/webm'|'audio/ogg';base64:string};
export type OrderDocument={base64:string};
export type OrderMessage={id:number;role:'customer'|'merchant';body:string;sentAt:string;audio?:true;document?:true};
export type OrderMessagePage={items:OrderMessage[];more:boolean};
export type OrderMessageNotification={orderId:number;latestId:number;count:number};
export type OrderMessageNotifications={items:OrderMessageNotification[];more:boolean};
export type OrderMessageHistoryItem={id:number;orderId:number;sentAt:string;read:boolean};
export type OrderMessageHistory={items:OrderMessageHistoryItem[];more:boolean};

export function validOrderMessageBody(body:string):boolean {
 const chars=Array.from(body);
 return chars.length>0&&chars.length<=1000&&body.trim()===body&&chars.every(char=>{
  const code=char.codePointAt(0)??0;
  return code>=32&&(code<127||code>159)&&code!==0xfffd&&(code<0xd800||code>0xdfff);
 });
}
export function validOrderAudio(value:unknown):value is OrderAudio {
 return record(value)&&Object.keys(value).length===2&&
  (value.mediaType==='audio/mp4'||value.mediaType==='audio/webm'||value.mediaType==='audio/ogg')&&
  typeof value.base64==='string'&&value.base64.length>=16&&value.base64.length<=1398104&&
  value.base64.length%4===0&&/^[A-Za-z0-9+/]+={0,2}$/.test(value.base64);
}
export function validOrderDocument(value:unknown):value is OrderDocument {
 if(!record(value)||Object.keys(value).length!==1||typeof value.base64!=='string')return false;
 const s=value.base64;
 if(s.length<16||s.length>1398104||s.length%4!==0||!/^[A-Za-z0-9+/]+={0,2}$/.test(s))return false;
 try{
  const head=atob(s.slice(0,8));
  const tail=atob(s.slice(Math.max(0,s.length-1368)));
  const size=s.length/4*3-(s.endsWith('==')?2:s.endsWith('=')?1:0);
  return size>=12&&size<=1048576&&head.startsWith('%PDF-')&&tail.includes('%%EOF');
 }catch{return false}
}
function parseMessage(value:unknown):OrderMessage {
 if(!record(value)||Object.keys(value).length!==(value.audio===true||value.document===true?5:4)||(value.audio!==undefined&&value.audio!==true)||
  (value.document!==undefined&&value.document!==true)||(value.audio===true&&value.document===true)||!storeId(value.id)||
  (value.role!=='customer'&&value.role!=='merchant')||typeof value.body!=='string'||!validOrderMessageBody(value.body)||
  typeof value.sentAt!=='string'||!Number.isFinite(Date.parse(value.sentAt)))throw new ServiceError(503);
 return {id:value.id,role:value.role,body:value.body,sentAt:value.sentAt,...(value.audio===true?{audio:true as const}:{}),
  ...(value.document===true?{document:true as const}:{})};
}
export function messageOperations(context:ClientContext){
 const {api,writeHeaders,bounded}=context;
 function validScope(order:number,store?:number,before?:number){
  if(!storeId(order)||(store!==undefined&&!storeId(store))||(before!==undefined&&!storeId(before)))throw new ServiceError(400);
 }
 return {
  messageHistory:(session:Session,store?:number,before?:number)=>bounded(async(signal):Promise<OrderMessageHistory>=>{
   if((store!==undefined&&!storeId(store))||(before!==undefined&&!storeId(before)))throw new ServiceError(400);
   const query=before===undefined?{}:{before};
   const r=store===undefined?
    await api.GET('/me/order-message-history',{signal,headers:writeHeaders(session),params:{query}}):
    await api.GET('/stores/{id}/order-message-history',{signal,headers:writeHeaders(session),params:{path:{id:store},query}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const data:unknown=r.data;
   if(!record(data)||Object.keys(data).length!==2||!Array.isArray(data.items)||data.items.length>20||
    typeof data.more!=='boolean'||(data.more&&data.items.length!==20))throw new ServiceError(503);
   const items=data.items.map((v:unknown):OrderMessageHistoryItem=>{
    if(!record(v)||Object.keys(v).length!==4||!storeId(v.id)||!storeId(v.orderId)||
     typeof v.sentAt!=='string'||!Number.isFinite(Date.parse(v.sentAt))||typeof v.read!=='boolean')throw new ServiceError(503);
    return {id:v.id,orderId:v.orderId,sentAt:v.sentAt,read:v.read};
   });
   if(new Set(items.map(i=>i.id)).size!==items.length||items.some((i,n)=>
    (before!==undefined&&i.id>=before)||(n>0&&(items[n-1]?.id??0)<=i.id)))throw new ServiceError(503);
   return {items,more:data.more};
  }),
  messageNotifications:(session:Session,store?:number,before?:number)=>bounded(async(signal):Promise<OrderMessageNotifications>=>{
   if((store!==undefined&&!storeId(store))||(before!==undefined&&!storeId(before)))throw new ServiceError(400);
   const query=before===undefined?{}:{before};
   const r=store===undefined?
    await api.GET('/me/order-message-notifications',{signal,headers:writeHeaders(session),params:{query}}):
    await api.GET('/stores/{id}/order-message-notifications',{signal,headers:writeHeaders(session),params:{path:{id:store},query}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const data:unknown=r.data;
   if(!record(data)||Object.keys(data).length!==2||!Array.isArray(data.items)||data.items.length>20||
    typeof data.more!=='boolean'||(data.more&&data.items.length!==20))throw new ServiceError(503);
   const items=data.items.map((v:unknown):OrderMessageNotification=>{
    if(!record(v)||Object.keys(v).length!==3||!storeId(v.orderId)||!storeId(v.latestId)||!storeId(v.count))throw new ServiceError(503);
    return {orderId:v.orderId,latestId:v.latestId,count:v.count};
   });
   if(new Set(items.map(i=>i.orderId)).size!==items.length||items.some((i,n)=>
    (before!==undefined&&i.latestId>=before)||(n>0&&(items[n-1]?.latestId??0)<=i.latestId)))throw new ServiceError(503);
   return {items,more:data.more};
  }),
  markMessagesRead:(session:Session,order:number,store:number|undefined,throughId:number)=>bounded(async(signal)=>{
   validScope(order,store,throughId);
   const body={throughId};
   const r=store===undefined?
    await api.POST('/orders/{id}/conversation/read',{signal,headers:writeHeaders(session),params:{path:{id:order}},body}):
    await api.POST('/stores/{id}/orders/{orderId}/messages/read',{signal,headers:writeHeaders(session),params:{path:{id:store,orderId:order}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data)||r.data.throughId!==throughId||Object.keys(r.data).length!==1)throw new ServiceError(503);
  }),
  orderMessages:(session:Session,order:number,store?:number,before?:number)=>bounded(async(signal):Promise<OrderMessagePage>=>{
   validScope(order,store,before);
   const query=before===undefined?{}:{before};
   const r=store===undefined?
    await api.GET('/orders/{id}/conversation/messages',{signal,headers:writeHeaders(session),params:{path:{id:order},query}}):
    await api.GET('/stores/{id}/orders/{orderId}/messages',{signal,headers:writeHeaders(session),params:{path:{id:store,orderId:order},query}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const data:unknown=r.data;
   if(!record(data)||Object.keys(data).length!==2||!Array.isArray(data.items)||data.items.length>50||typeof data.more!=='boolean'||
    (data.more&&data.items.length!==50))throw new ServiceError(503);
   const items=data.items.map(parseMessage);
   if(items.some((m,i)=>(before!==undefined&&m.id>=before)||(i>0&&(items[i-1]?.id??0)<=m.id)))throw new ServiceError(503);
   return {items,more:data.more};
  }),
  orderAudio:(session:Session,order:number,store:number|undefined,message:number)=>bounded(async(signal):Promise<OrderAudio>=>{
   validScope(order,store,message);
   const r=store===undefined?
    await api.GET('/orders/{id}/conversation/messages/{messageId}/audio',{signal,headers:writeHeaders(session),params:{path:{id:order,messageId:message}}}):
    await api.GET('/stores/{id}/orders/{orderId}/messages/{messageId}/audio',{signal,headers:writeHeaders(session),params:{path:{id:store,orderId:order,messageId:message}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!validOrderAudio(r.data))throw new ServiceError(503);
   return r.data;
  }),
  orderDocument:(session:Session,order:number,store:number|undefined,message:number)=>bounded(async(signal):Promise<OrderDocument>=>{
   validScope(order,store,message);
   const r=store===undefined?
    await api.GET('/orders/{id}/conversation/messages/{messageId}/document',{signal,headers:writeHeaders(session),params:{path:{id:order,messageId:message}}}):
    await api.GET('/stores/{id}/orders/{orderId}/messages/{messageId}/document',{signal,headers:writeHeaders(session),params:{path:{id:store,orderId:order,messageId:message}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!validOrderDocument(r.data))throw new ServiceError(503);
   return r.data;
  }),
  sendOrderDocument:(session:Session,order:number,store:number|undefined,requestId:string,document:OrderDocument)=>bounded(async(signal)=>{
   validScope(order,store);
   if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(requestId)||
    requestId==='00000000-0000-0000-0000-000000000000'||!validOrderDocument(document))throw new ServiceError(400);
   const body={requestId,body:'مستند PDF',documentBase64:document.base64};
   const r=store===undefined?
    await api.POST('/orders/{id}/conversation/messages',{signal,headers:writeHeaders(session),params:{path:{id:order}},body}):
    await api.POST('/stores/{id}/orders/{orderId}/messages',{signal,headers:writeHeaders(session),params:{path:{id:store,orderId:order}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const message=parseMessage(r.data);
   if(!message.document||message.body!==body.body||message.role!==(store===undefined?'customer':'merchant'))throw new ServiceError(503);
   return message;
  }),
  sendOrderAudio:(session:Session,order:number,store:number|undefined,requestId:string,audio:OrderAudio)=>bounded(async(signal)=>{
   validScope(order,store);
   if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(requestId)||
    requestId==='00000000-0000-0000-0000-000000000000'||!validOrderAudio(audio))throw new ServiceError(400);
   const body={requestId,body:'رسالة صوتية',audioType:audio.mediaType,audioBase64:audio.base64};
   const r=store===undefined?
    await api.POST('/orders/{id}/conversation/messages',{signal,headers:writeHeaders(session),params:{path:{id:order}},body}):
    await api.POST('/stores/{id}/orders/{orderId}/messages',{signal,headers:writeHeaders(session),params:{path:{id:store,orderId:order}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const message=parseMessage(r.data);
   if(!message.audio||message.body!==body.body||message.role!==(store===undefined?'customer':'merchant'))throw new ServiceError(503);
   return message;
  }),
  sendOrderMessage:(session:Session,order:number,store:number|undefined,requestId:string,body:string)=>bounded(async(signal)=>{
   validScope(order,store);
   if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(requestId)||
    requestId==='00000000-0000-0000-0000-000000000000'||!validOrderMessageBody(body))throw new ServiceError(400);
   const input={requestId,body};
   const r=store===undefined?
    await api.POST('/orders/{id}/conversation/messages',{signal,headers:writeHeaders(session),params:{path:{id:order}},body:input}):
    await api.POST('/stores/{id}/orders/{orderId}/messages',{signal,headers:writeHeaders(session),params:{path:{id:store,orderId:order}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const message=parseMessage(r.data);
   if(message.audio||message.document||message.body!==body||message.role!==(store===undefined?'customer':'merchant'))throw new ServiceError(503);
   return message;
  })
 };
}
