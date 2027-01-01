import {parseProductReportSnapshot,parseProductReportPreparation,validReportVersion,type ProductReportSnapshot} from '../catalog/product-report-contract';
import {parseStorePolicies,type StorePage} from '../content/store-pages';
import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp as date,record,storeId,trimmedText} from '../../validation/primitives';

function supportOrderMatches(items:readonly {orderId:number|null}[],orderId:number|undefined):boolean {
 return orderId===undefined||items.every(item=>item.orderId===orderId);
}

export type SupportCase={id:number;orderId:number|null;rideId?:number;reporterRole?:'captain';productReport?:ProductReportSnapshot;subject:string;state:'open'|'resolved';createdAt:string;latestMessageId:number;resolution:string|null;warrantyItemId?:number;warrantyPolicyRevision?:number};
export type SupportMessage={id:number;role:'customer'|'operator'|'captain';body:string;createdAt:string};
export type SupportNotification={id:number;caseId:number;kind:'reply'|'resolved';createdAt:string};
export type SupportNotificationHistoryItem=SupportNotification&{read:boolean};
export type SupportNotificationHistoryPage={items:SupportNotificationHistoryItem[];more:boolean};
export type SupportNotificationPage={items:SupportNotification[];more:boolean};
export type SupportEscalation={caseId:number;actorId:number;reason:string;createdAt:string};
export type SupportNote={id:number;body:string;createdAt:string};
export type SupportNotePage={items:SupportNote[];more:boolean};
export type SupportCaseList={items:SupportCase[];more:boolean};
export type SupportCasePage={case:SupportCase;items:SupportMessage[];more:boolean;warrantyPolicy?:StorePage};
function parseCase(v:unknown):SupportCase{
 if(!record(v)||Object.keys(v).length!==7+Number(v.reporterRole!==undefined)+Number(v.warrantyItemId!==undefined)*2+Number(v.productReport!==undefined)+Number(v.rideId!==undefined)||!storeId(v.id)||
  (v.reporterRole!==undefined&&(v.reporterRole!=='captain'||!storeId(v.rideId)))||
  !(storeId(v.orderId)&&v.productReport===undefined&&v.rideId===undefined||
    v.orderId===null&&storeId(v.rideId)&&v.productReport===undefined&&v.warrantyItemId===undefined||
    v.orderId===null&&v.rideId===undefined&&v.productReport!==undefined&&v.warrantyItemId===undefined)||
  !storeId(v.latestMessageId)||(v.state!=='open'&&v.state!=='resolved')||!date(v.createdAt))throw new ServiceError(503);
 if((v.warrantyItemId===undefined)!==(v.warrantyPolicyRevision===undefined)||v.warrantyItemId!==undefined&&(!storeId(v.warrantyItemId)||typeof v.warrantyPolicyRevision!=='number'||!Number.isSafeInteger(v.warrantyPolicyRevision)||v.warrantyPolicyRevision<0))throw new ServiceError(503);
 if(v.state==='open'&&v.resolution!==null)throw new ServiceError(503);
 return {id:v.id,orderId:v.orderId as number|null,...(v.reporterRole===undefined?{}:{reporterRole:v.reporterRole as 'captain'}),...(v.rideId===undefined?{}:{rideId:v.rideId as number}),...(v.productReport===undefined?{}:{productReport:parseProductReportSnapshot(v.productReport)}),...(v.warrantyItemId===undefined?{}:{warrantyItemId:v.warrantyItemId as number,warrantyPolicyRevision:v.warrantyPolicyRevision as number}),subject:trimmedText(v.subject,120,503),state:v.state,createdAt:v.createdAt,latestMessageId:v.latestMessageId,resolution:v.resolution===null?null:trimmedText(v.resolution,1000,503)};
}
function parseEscalation(v:unknown,id:number):SupportEscalation{
 if(!record(v)||Object.keys(v).length!==4||v.caseId!==id||!storeId(v.actorId)||!date(v.createdAt))throw new ServiceError(503);
 return {caseId:id,actorId:v.actorId,reason:trimmedText(v.reason,1000,503),createdAt:v.createdAt};
}
function parseNotification(v:unknown):SupportNotification{
 if(!record(v)||Object.keys(v).length!==4||!storeId(v.id)||!storeId(v.caseId)||(v.kind!=='reply'&&v.kind!=='resolved')||!date(v.createdAt))throw new ServiceError(503);
 return {id:v.id,caseId:v.caseId,kind:v.kind,createdAt:v.createdAt};
}
function parseNote(v:unknown):SupportNote{
 if(!record(v)||Object.keys(v).length!==3||!storeId(v.id)||!date(v.createdAt))throw new ServiceError(503);
 return {id:v.id,body:trimmedText(v.body,1000,503),createdAt:v.createdAt};
}
function parseMessage(v:unknown):SupportMessage{
 if(!record(v)||Object.keys(v).length!==4||!storeId(v.id)||(v.role!=='customer'&&v.role!=='operator'&&v.role!=='captain')||!date(v.createdAt))throw new ServiceError(503);
 return {id:v.id,role:v.role,body:trimmedText(v.body,1000,503),createdAt:v.createdAt};
}
export function supportOperations({api,writeHeaders,bounded}:ClientContext){
 function ids(id?:number,before?:number){if((id!==undefined&&!storeId(id))||(before!==undefined&&!storeId(before)))throw new ServiceError(400)}
 function page<T extends {id:number}>(v:unknown,parse:(v:unknown)=>T,before?:number,position:(item:T)=>number=(item=>item.id)){
  if(!record(v)||!Array.isArray(v.items)||v.items.length>50||typeof v.more!=='boolean'||(v.more&&v.items.length!==50))throw new ServiceError(503);
  const items=v.items.map(parse);
  if(items.some((x,i)=>{const prev=items[i-1];return (before!==undefined&&position(x)>=before)||(prev!==undefined&&position(prev)<=position(x));}))throw new ServiceError(503);
  return {items,more:v.more};
 }
 function key(v:string){if(!isNonNilUuid(v)||v!==v.toLowerCase())throw new ServiceError(400)}
 return {
  captainRideSupportCases:(s:Session,rideId?:number,before?:number)=>bounded(async signal=>{
   ids(rideId,before);
   const r=await api.GET('/captain/support/cases',{signal,headers:writeHeaders(s),params:{query:{...(rideId===undefined?{}:{rideId}),...(before===undefined?{}:{before})}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=page(r.data,parseCase,before,c=>c.latestMessageId);
   if(result.items.some(c=>c.reporterRole!=='captain'||c.rideId===undefined||(rideId!==undefined&&c.rideId!==rideId)))throw new ServiceError(503);
   return result;
  }),
  captainRideSupportCaseByRequest:(s:Session,rideId:number,requestId:string)=>bounded(async signal=>{
   ids(rideId);key(requestId);
   const r=await api.GET('/captain/support/cases/requests/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
   if(r.response.status===404)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=parseCase(r.data);
   if(c.reporterRole!=='captain'||c.rideId!==rideId)throw new ServiceError(503);
   return c;
  }),
  createCaptainRideSupportCase:(s:Session,rideId:number,requestId:string,subject:string,body:string)=>bounded(async signal=>{
   ids(rideId);key(requestId);trimmedText(subject,120,400);trimmedText(body,1000,400);
   const r=await api.POST('/captain/support/cases',{signal,headers:writeHeaders(s),body:{rideId,requestId,subject,body}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=parseCase(r.data);
   if(c.reporterRole!=='captain'||c.rideId!==rideId||c.subject!==subject)throw new ServiceError(503);
   return c;
  }),
  captainRideSupportCase:(s:Session,id:number,before?:number)=>bounded(async signal=>{
   ids(id,before);
   const r=await api.GET('/captain/support/cases/{id}',{signal,headers:writeHeaders(s),params:{path:{id},query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data)||Object.keys(r.data).length!==3)throw new ServiceError(503);
   const c=parseCase(r.data.case),messages=page(r.data,parseMessage,before);
   if(c.id!==id||c.reporterRole!=='captain'||messages.items.some(m=>m.role==='customer'||m.id>c.latestMessageId))throw new ServiceError(503);
   return {case:c,...messages};
  }),
  captainRideReplyByRequest:(s:Session,id:number,requestId:string)=>bounded(async signal=>{
   ids(id);key(requestId);
   const r=await api.GET('/captain/support/cases/{id}/replies/requests/{requestId}',{signal,headers:writeHeaders(s),params:{path:{id,requestId}}});
   if(r.response.status===404)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const m=parseMessage(r.data);
   if(m.role!=='captain')throw new ServiceError(503);
   return m;
  }),
  replyCaptainRideSupportCase:(s:Session,id:number,requestId:string,body:string)=>bounded(async signal=>{
   ids(id);key(requestId);trimmedText(body,1000,400);
   const r=await api.POST('/captain/support/cases/{id}/replies',{signal,headers:writeHeaders(s),params:{path:{id}},body:{requestId,body}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const m=parseMessage(r.data);
   if(m.role!=='captain'||m.body!==body)throw new ServiceError(503);
   return m;
  }),
  supportCases:(s:Session,operator=false,before?:number,state?:'all'|'open'|'resolved'|'escalated',orderId?:number,service?:'shopping'|'rides')=>bounded(async(signal):Promise<SupportCaseList>=>{
   ids(orderId,before);
   if(state!==undefined&&(!operator||!['all','open','resolved','escalated'].includes(state)))throw new ServiceError(400);
   if(service!==undefined&&(!operator||orderId!==undefined||!['shopping','rides'].includes(service)))throw new ServiceError(400);
   const params={query:{...(before===undefined?{}:{before}),...(orderId===undefined?{}:{orderId})}};const headers=writeHeaders(s);
   const r=operator?await api.GET('/operator/support/cases',{signal,headers,params:{query:{...params.query,...(state?{state}:{}),...(service?{service}:{})}}}):await api.GET('/me/support/cases',{signal,headers,params});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=page(r.data,parseCase,before,c=>c.latestMessageId);
   if((!operator&&result.items.some(c=>c.reporterRole!==undefined))||!supportOrderMatches(result.items,orderId))throw new ServiceError(503);
   if(service&&result.items.some(c=>(c.rideId!==undefined)!==(service==='rides')))throw new ServiceError(503);
   if(state&&state!=='all'&&result.items.some(c=>c.state!==(state==='escalated'?'open':state)))throw new ServiceError(503);
   return result;
  }),
  supportCase:(s:Session,id:number,operator=false,before?:number,orderId?:number)=>bounded(async(signal):Promise<SupportCasePage>=>{
   ids(orderId);ids(id,before);
   ids(id,before);const params={path:{id},query:before===undefined?{}:{before}};const headers=writeHeaders(s);
   const r=operator?await api.GET('/operator/support/cases/{id}',{signal,headers,params}):await api.GET('/me/support/cases/{id}',{signal,headers,params});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data)||Object.keys(r.data).length!==3+Number(r.data.warrantyPolicy!==undefined))throw new ServiceError(503);
   const c=parseCase(r.data.case);if(c.id!==id||(!operator&&c.reporterRole!==undefined)||!supportOrderMatches([c],orderId))throw new ServiceError(503);
   let policy:StorePage|undefined;
   if(r.data.warrantyPolicy!==undefined){
    const raw=r.data.warrantyPolicy;
    if(!record(raw)||!storeId(raw.storeId))throw new ServiceError(503);
    policy=parseStorePolicies([raw],raw.storeId)[0];
    if(policy?.kind!=='warranty'||policy.revision!==c.warrantyPolicyRevision)throw new ServiceError(503);
   }
   if(!!c.warrantyPolicyRevision!==!!policy)throw new ServiceError(503);
   return {case:c,...page(r.data,parseMessage,before),...(policy?{warrantyPolicy:policy}:{})};
  }),
  prepareProductReport:(s:Session,offerId:number)=>bounded(async signal=>{
   ids(offerId);
   const r=await api.GET('/me/support/product-reports/offers/{id}',{signal,headers:writeHeaders(s),params:{path:{id:offerId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parseProductReportPreparation(r.data);
   if(result.report.offerId!==offerId)throw new ServiceError(503);
   return result;
  }),
  productReportByRequest:(s:Session,offerId:number,requestId:string)=>bounded(async signal=>{
   ids(offerId);key(requestId);
   const r=await api.GET('/me/support/product-reports/requests/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
   if(r.response.status===404)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=parseCase(r.data);
   if(c.orderId!==null||c.productReport?.offerId!==offerId)throw new ServiceError(503);
   return c;
  }),
  createProductReport:(s:Session,offerId:number,requestId:string,version:string,body:string)=>bounded(async(signal)=>{
   ids(offerId);key(requestId);if(!validReportVersion(version))throw new ServiceError(400);trimmedText(body,1000,400);
   const r=await api.POST('/me/support/product-reports',{signal,headers:writeHeaders(s),body:{offerId,requestId,version,body}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=parseCase(r.data);
   if(c.orderId!==null||c.productReport?.offerId!==offerId)throw new ServiceError(503);
   return c;
  }),
  createSupportCase:(s:Session,orderId:number,requestId:string,subject:string,body:string,warrantyItemId?:number)=>bounded(async(signal)=>{
   ids(orderId,warrantyItemId);key(requestId);trimmedText(subject,120,400);trimmedText(body,1000,400);
   const r=await api.POST('/me/support/cases',{signal,headers:writeHeaders(s),body:{orderId,requestId,subject,body,...(warrantyItemId===undefined?{}:{warrantyItemId})}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=parseCase(r.data);if(c.orderId!==orderId||c.subject!==subject||c.warrantyItemId!==warrantyItemId)throw new ServiceError(503);return c;
  }),
  rideSupportCaseByRequest:(s:Session,rideId:number,requestId:string)=>bounded(async signal=>{
   ids(rideId);key(requestId);
   const r=await api.GET('/me/support/ride-cases/requests/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
   if(r.response.status===404)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=parseCase(r.data);
   if(c.rideId!==rideId||c.orderId!==null)throw new ServiceError(503);
   return c;
  }),
  createRideSupportCase:(s:Session,rideId:number,requestId:string,subject:string,body:string)=>bounded(async(signal)=>{
   ids(rideId);key(requestId);trimmedText(subject,120,400);trimmedText(body,1000,400);
   const r=await api.POST('/me/support/cases',{signal,headers:writeHeaders(s),body:{rideId,requestId,subject,body}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=parseCase(r.data);if(c.rideId!==rideId||c.subject!==subject)throw new ServiceError(503);return c;
  }),
  replySupportCase:(s:Session,id:number,operator:boolean,requestId:string,body:string)=>bounded(async(signal)=>{
   ids(id);key(requestId);trimmedText(body,1000,400);
   const opts={signal,headers:writeHeaders(s),params:{path:{id}},body:{requestId,body}};
   const r=operator?await api.POST('/operator/support/cases/{id}/replies',opts):await api.POST('/me/support/cases/{id}/replies',opts);
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const m=parseMessage(r.data);if(m.body!==body||m.role!==(operator?'operator':'customer'))throw new ServiceError(503);return m;
  }),
  supportNotifications:(s:Session,before?:number)=>bounded(async(signal):Promise<SupportNotificationPage>=>{
   ids(undefined,before);const r=await api.GET('/me/support/notifications',{signal,headers:writeHeaders(s),params:{query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return page(r.data,parseNotification,before);
  }),
  supportNotificationHistory:(s:Session,before?:number)=>bounded(async(signal):Promise<SupportNotificationHistoryPage>=>{
   ids(undefined,before);const r=await api.GET('/me/support/notification-history',{signal,headers:writeHeaders(s),params:{query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return page(r.data,(v):SupportNotificationHistoryItem=>{
    if(!record(v)||Object.keys(v).length!==5||typeof v.read!=='boolean')throw new ServiceError(503);
    const {read,...notification}=v;return {...parseNotification(notification),read};
   },before);
  }),
  readSupportNotification:(s:Session,id:number)=>bounded(async(signal)=>{
   ids(id);const r=await api.POST('/me/support/notifications/{id}/read',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data)||Object.keys(r.data).length!==1||r.data.id!==id)throw new ServiceError(503);
  }),
  supportEscalation:(s:Session,id:number)=>bounded(async(signal):Promise<SupportEscalation|null>=>{
   ids(id);const r=await api.GET('/operator/support/cases/{id}/escalation',{signal,headers:writeHeaders(s),params:{path:{id}}});
   if(r.response.status===404)return null;
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseEscalation(r.data,id);
  }),
  escalateSupportCase:(s:Session,id:number,requestId:string,reason:string)=>bounded(async(signal)=>{
   ids(id);key(requestId);trimmedText(reason,1000,400);
   const r=await api.POST('/operator/support/cases/{id}/escalation',{signal,headers:writeHeaders(s),params:{path:{id}},body:{requestId,reason}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const e=parseEscalation(r.data,id);if(e.reason!==reason)throw new ServiceError(503);return e;
  }),
  supportNotes:(s:Session,id:number,before?:number)=>bounded(async(signal):Promise<SupportNotePage>=>{
   ids(id,before);const r=await api.GET('/operator/support/cases/{id}/notes',{signal,headers:writeHeaders(s),params:{path:{id},query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return page(r.data,parseNote,before);
  }),
  addSupportNote:(s:Session,id:number,requestId:string,body:string)=>bounded(async(signal)=>{
   ids(id);key(requestId);trimmedText(body,1000,400);
   const r=await api.POST('/operator/support/cases/{id}/notes',{signal,headers:writeHeaders(s),params:{path:{id}},body:{requestId,body}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const note=parseNote(r.data);if(note.body!==body)throw new ServiceError(503);return note;
  }),
  resolveSupportCase:(s:Session,id:number,explanation:string)=>bounded(async(signal)=>{
   ids(id);trimmedText(explanation,1000,400);const r=await api.POST('/operator/support/cases/{id}/resolve',{signal,headers:writeHeaders(s),params:{path:{id}},body:{explanation}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=parseCase(r.data);if(c.id!==id||c.state!=='resolved'||c.resolution!==explanation)throw new ServiceError(503);return c;
  })
 };
}
