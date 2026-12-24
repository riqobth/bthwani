import type {ClientContext} from '../client-context';
import type {Session} from '../contracts';
import type {components} from '../generated/api.generated';
import {ServiceError} from '../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId,trimmedText,validCurrencyCode} from '../validation/primitives';
import {validOrderDocument} from './messages';

type Schemas=components['schemas'];
export type ServicePolicy=Schemas['ServicePolicy'];
export type ServicePolicyPage=Schemas['ServicePolicyPage'];
export type SaveServicePolicyInput=Schemas['SaveServicePolicyInput'];
export type ServiceRequest=Schemas['ServiceRequest'];
export type ServiceRequestPage=Schemas['ServiceRequestPage'];
export type CreateServiceRequestInput=Schemas['CreateServiceRequestInput'];
export type UploadServiceDocumentInput=Schemas['UploadServiceDocumentInput'];
export type QuoteServiceRequestInput=Schemas['QuoteServiceRequestInput'];
export type ServiceRequestTransitionInput=Schemas['ServiceRequestTransitionInput'];

const invalid=():never=>{throw new ServiceError(503)};
const bad=():never=>{throw new ServiceError(400)};
const obj=(v:unknown,n:number):v is Record<string,unknown>=>record(v)&&!Array.isArray(v)&&Object.keys(v).length===n;
const code=(v:unknown):v is string=>typeof v==='string'&&/^[a-z][a-z0-9_]{1,47}$/.test(v);
const uuid=(v:unknown):v is string=>isNonNilUuid(v)&&v===v.toLowerCase();
const coord=(v:unknown,max:number):v is number=>typeof v==='number'&&Number.isFinite(v)&&Math.abs(v)<=max;
function kinds(v:unknown):v is string[]{
 return Array.isArray(v)&&v.length<=8&&v.every(code)&&new Set(v).size===v.length;
}
function location(v:Record<string,unknown>,status:number):boolean{
 const keys=['pickupAddress','pickupLatitude','pickupLongitude','dropoffAddress','dropoffLatitude','dropoffLongitude'];
 if(keys.every(k=>v[k]===undefined||v[k]===null))return false;
 trimmedText(v.pickupAddress,240,status);trimmedText(v.dropoffAddress,240,status);
 if(!coord(v.pickupLatitude,90)||!coord(v.dropoffLatitude,90)||!coord(v.pickupLongitude,180)||!coord(v.dropoffLongitude,180))
  throw new ServiceError(status);
 return true;
}
function policy(v:unknown):ServicePolicy{
 if(!obj(v,8)||!code(v.code)||!storeId(v.revision)||typeof v.active!=='boolean'||
  typeof v.requiresLocations!=='boolean'||!kinds(v.requiredDocumentKinds))return invalid();
 trimmedText(v.name,120,503);trimmedText(v.quoteTerms,1000,503);trimmedText(v.cancellationTerms,1000,503);
 return v as ServicePolicy;
}
function request(v:unknown):ServiceRequest{
 if(!obj(v,18)||!storeId(v.id)||!storeId(v.customerPersonId)||!storeId(v.revision)||
  typeof v.status!=='string'||!['requested','quoted','accepted','cancelled'].includes(v.status)||
  !Array.isArray(v.documents)||v.documents.length>8||!isTimestamp(v.createdAt)||!isTimestamp(v.updatedAt))return invalid();
 trimmedText(v.description,1000,503);
 const p=policy(v.policy),hasLocations=location(v,503);
 if(p.requiresLocations&&!hasLocations)return invalid();
 const docs=v.documents.map((d:unknown)=>{
  if(!obj(d,3)||!storeId(d.id)||!code(d.kind)||!isTimestamp(d.createdAt)||!p.requiredDocumentKinds.includes(d.kind))return invalid();
  return d;
 });
 if(new Set(docs.map(d=>d.kind)).size!==docs.length||new Set(docs.map(d=>d.id)).size!==docs.length)return invalid();
 if(v.quote!==null){
  const q=v.quote;
  if(!obj(q,6)||!storeId(q.revision)||!nonnegativeMinor(q.amountMinor)||!validCurrencyCode(q.currency)||
   !isTimestamp(q.expiresAt)||!isTimestamp(q.createdAt))return invalid();
  trimmedText(q.scope,1000,503);
 }
 if(v.status==='quoted'&&v.quote===null)return invalid();
 if(v.status==='accepted'){
  if(!record(v.quote)||!storeId(v.acceptedQuoteRevision)||v.quote.revision!==v.acceptedQuoteRevision||!isTimestamp(v.acceptedAt))return invalid();
 }else if(v.acceptedQuoteRevision!==null||v.acceptedAt!==null)return invalid();
 if((v.status==='requested'||v.status==='cancelled')&&v.quote!==null)return invalid();
 if(record(v.quote)&&(v.quote.revision as number)>v.revision)return invalid();
 return v as ServiceRequest;
}
function page(v:unknown,before?:number):ServiceRequestPage{
 if(!obj(v,2)||!Array.isArray(v.items)||v.items.length>50||typeof v.more!=='boolean'||(v.more&&v.items.length!==50))return invalid();
 const items=v.items.map(request);
 if(items.some((x,i)=>{const previous=items[i-1];return (before!==undefined&&x.id>=before)||(i>0&&(!previous||previous.id<=x.id))}))return invalid();
 return {items,more:v.more};
}
function policyPage(v:unknown,after?:string):ServicePolicyPage{
 if(!obj(v,2)||!Array.isArray(v.items)||v.items.length>50||typeof v.more!=='boolean'||
  (v.more&&v.items.length!==50))return invalid();
 const items=v.items.map(policy);
 if(items.some((p,i)=>{const previous=items[i-1];return (after!==undefined&&p.code<=after)||(i>0&&(!previous||previous.code>=p.code))}))return invalid();
 return {items,more:v.more};
}
function id(v:unknown){if(!storeId(v))bad()}
function cursor(v?:number){if(v!==undefined)id(v)}
function samePolicy(p:ServicePolicy,b:SaveServicePolicyInput){
 return p.code===b.code&&p.name===b.name&&p.active===b.active&&p.requiresLocations===b.requiresLocations&&
  p.quoteTerms===b.quoteTerms&&p.cancellationTerms===b.cancellationTerms&&
  JSON.stringify(p.requiredDocumentKinds)===JSON.stringify(b.requiredDocumentKinds);
}
function validPolicyInput(b:SaveServicePolicyInput){
 if(!obj(b,8)||!code(b.code)||!nonnegativeMinor(b.revision)||b.revision>=Number.MAX_SAFE_INTEGER||
  typeof b.active!=='boolean'||typeof b.requiresLocations!=='boolean'||!kinds(b.requiredDocumentKinds))bad();
 trimmedText(b.name,120,400);trimmedText(b.quoteTerms,1000,400);trimmedText(b.cancellationTerms,1000,400);
}
function validCreate(b:CreateServiceRequestInput){
 if(!record(b)||!uuid(b.requestId)||!code(b.policyCode)||!storeId(b.policyRevision)||
  Object.keys(b).some(k=>!['requestId','policyCode','policyRevision','description','pickupAddress','pickupLatitude','pickupLongitude','dropoffAddress','dropoffLatitude','dropoffLongitude'].includes(k)))bad();
 trimmedText(b.description,1000,400);location(b,400);
}
function validTransition(b:ServiceRequestTransitionInput){if(!obj(b,1)||!storeId(b.revision)||b.revision>=Number.MAX_SAFE_INTEGER)bad()}
export function enterpriseServiceOperations({api,headers,writeHeaders,bounded}:ClientContext){
 const result=(r:{response:Response;data?:unknown}):unknown=>{
  if(!r.response.ok)throw new ServiceError(r.response.status);
  return r.data;
 };
 async function pdf(r:{response:Response;data?:unknown}):Promise<Blob>{
  const data=result(r);
  if(!(data instanceof Blob)||data.size<12||data.size>1048576||
   r.response.headers.get('content-type')?.split(';')[0]?.toLowerCase()!=='application/pdf')return invalid();
  return data;
 }
 return {
  customerServicePolicies:(s:Session,after?:string)=>bounded(async signal=>{
   if(after!==undefined&&!code(after))bad();
   const p=policyPage(result(await api.GET('/logistics/service-policies',{signal,headers:headers(s),params:{query:after===undefined?{}:{after}}})),after);
   if(p.items.some(v=>!v.active))return invalid();return p;
  }),
  operatorServicePolicies:(s:Session,after?:string)=>bounded(async signal=>{
   if(after!==undefined&&!code(after))bad();
   return policyPage(result(await api.GET('/operator/logistics/service-policies',{signal,headers:writeHeaders(s),params:{query:after===undefined?{}:{after}}})),after);
  }),
  saveOperatorServicePolicy:(s:Session,b:SaveServicePolicyInput)=>bounded(async signal=>{
   validPolicyInput(b);
   const p=policy(result(await api.PUT('/operator/logistics/service-policies',{signal,headers:writeHeaders(s),body:b})));
   if(p.revision!==b.revision+1||!samePolicy(p,b))return invalid();
   return p;
  }),
  customerServiceRequests:(s:Session,before?:number)=>bounded(async signal=>{
   cursor(before);return page(result(await api.GET('/logistics/service-requests',{signal,headers:headers(s),params:{query:before===undefined?{}:{before}}})),before);
  }),
  operatorServiceRequests:(s:Session,before?:number)=>bounded(async signal=>{
   cursor(before);return page(result(await api.GET('/operator/logistics/service-requests',{signal,headers:writeHeaders(s),params:{query:before===undefined?{}:{before}}})),before);
  }),
  customerServiceRequest:(s:Session,idValue:number)=>bounded(async signal=>{
   id(idValue);const r=request(result(await api.GET('/logistics/service-requests/{id}',{signal,headers:headers(s),params:{path:{id:idValue}}})));
   if(r.id!==idValue)return invalid();return r;
  }),
  operatorServiceRequest:(s:Session,idValue:number)=>bounded(async signal=>{
   id(idValue);const r=request(result(await api.GET('/operator/logistics/service-requests/{id}',{signal,headers:writeHeaders(s),params:{path:{id:idValue}}})));
   if(r.id!==idValue)return invalid();return r;
  }),
  getCustomerServiceRequestByRequestId:(s:Session,requestId:string)=>bounded(async signal=>{
   if(!uuid(requestId))bad();
   return request(result(await api.GET('/logistics/service-requests/by-request/{requestId}',{signal,headers:headers(s),params:{path:{requestId}}})));
  }),
  createCustomerServiceRequest:(s:Session,b:CreateServiceRequestInput)=>bounded(async signal=>{
   validCreate(b);
   const r=request(result(await api.POST('/logistics/service-requests',{signal,headers:writeHeaders(s),body:b})));
   if(r.policy.code!==b.policyCode||r.policy.revision!==b.policyRevision||r.description!==b.description||
    (['pickupAddress','pickupLatitude','pickupLongitude','dropoffAddress','dropoffLatitude','dropoffLongitude'] as const).some(k=>(r[k]??null)!==(b[k]??null)))return invalid();
   return r;
  }),
  uploadCustomerServiceDocument:(s:Session,idValue:number,b:UploadServiceDocumentInput)=>bounded(async signal=>{
   id(idValue);
   if(!obj(b,4)||!storeId(b.revision)||b.revision>=Number.MAX_SAFE_INTEGER||!uuid(b.requestId)||!code(b.kind)||
    !validOrderDocument({base64:b.base64}))bad();
   const r=request(result(await api.POST('/logistics/service-requests/{id}/documents',{signal,headers:writeHeaders(s),params:{path:{id:idValue}},body:b})));
   if(r.id!==idValue||!r.documents.some(d=>d.kind===b.kind))return invalid();
   return r;
  }),
  readCustomerServiceDocument:(s:Session,idValue:number,documentId:number)=>bounded(async signal=>{
   id(idValue);id(documentId);
   return pdf(await api.GET('/logistics/service-requests/{id}/documents/{documentId}',{signal,headers:headers(s),params:{path:{id:idValue,documentId}},parseAs:'blob'}));
  }),
  readOperatorServiceDocument:(s:Session,idValue:number,documentId:number)=>bounded(async signal=>{
   id(idValue);id(documentId);
   return pdf(await api.GET('/operator/logistics/service-requests/{id}/documents/{documentId}',{signal,headers:writeHeaders(s),params:{path:{id:idValue,documentId}},parseAs:'blob'}));
  }),
  quoteOperatorServiceRequest:(s:Session,idValue:number,b:QuoteServiceRequestInput)=>bounded(async signal=>{
   id(idValue);
   if(!obj(b,6)||!storeId(b.revision)||b.revision>=Number.MAX_SAFE_INTEGER||!uuid(b.requestId)||
    !nonnegativeMinor(b.amountMinor)||!validCurrencyCode(b.currency)||!isTimestamp(b.expiresAt))bad();
   trimmedText(b.scope,1000,400);
   const r=request(result(await api.POST('/operator/logistics/service-requests/{id}/quote',{signal,headers:writeHeaders(s),params:{path:{id:idValue}},body:b})));
   if(r.id!==idValue||!r.quote||r.quote.revision!==b.revision+1||r.quote.amountMinor!==b.amountMinor||
    r.quote.currency!==b.currency||r.quote.scope!==b.scope||Date.parse(r.quote.expiresAt)!==Date.parse(b.expiresAt))return invalid();
   return r;
  }),
  acceptCustomerServiceQuote:(s:Session,idValue:number,b:ServiceRequestTransitionInput)=>bounded(async signal=>{
   id(idValue);validTransition(b);
   const r=request(result(await api.POST('/logistics/service-requests/{id}/accept-quote',{signal,headers:writeHeaders(s),params:{path:{id:idValue}},body:b})));
   if(r.id!==idValue||r.status!=='accepted'||r.acceptedQuoteRevision!==b.revision)return invalid();return r;
  }),
  cancelCustomerServiceRequest:(s:Session,idValue:number,b:ServiceRequestTransitionInput)=>bounded(async signal=>{
   id(idValue);validTransition(b);
   const r=request(result(await api.POST('/logistics/service-requests/{id}/cancel',{signal,headers:writeHeaders(s),params:{path:{id:idValue}},body:b})));
   if(r.id!==idValue||r.status!=='cancelled')return invalid();return r;
  }),
 };
}
