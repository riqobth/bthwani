import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,record,storeId,trimmedText} from '../../validation/primitives';

type Schemas=components['schemas'];
export type StoreSupportGrant=Schemas['StoreSupportGrant'];
export type StoreSupportAccessPage=Schemas['StoreSupportAccessPage'];
export type StoreSupportProjection=Schemas['StoreSupportProjection'];
export type GrantStoreSupportInput=Schemas['GrantStoreSupportInput'];
export type RevokeStoreSupportInput=Schemas['RevokeStoreSupportInput'];
export class StoreSupportRequestError extends ServiceError {
 constructor(status:number,public readonly requestFenced:boolean){super(status)}
}
const invalid=():never=>{throw new ServiceError(503)};
function id(v:unknown):asserts v is number{if(!storeId(v))throw new ServiceError(400)}
function reason(v:unknown){if(typeof v!=='string')throw new ServiceError(400);return trimmedText(v,240,400)}
function key(v:unknown){if(!isNonNilUuid(v)||v!==v.toLowerCase())throw new ServiceError(400)}
function grant(v:unknown):StoreSupportGrant{
 if(!record(v)||Object.keys(v).length!==10||!storeId(v.id)||!storeId(v.caseId)||!storeId(v.supportPersonId)||
  !Number.isSafeInteger(v.ttlSeconds)||Number(v.ttlSeconds)<60||Number(v.ttlSeconds)>14400||
  !storeId(v.revision)||!isTimestamp(v.createdAt)||!isTimestamp(v.expiresAt)||
  Date.parse(v.expiresAt)<=Date.parse(v.createdAt)||
  !['active','expired','revoked'].includes(String(v.state))||
  (v.revokedAt!==null&&!isTimestamp(v.revokedAt))||((v.state==='revoked')!==(v.revokedAt!==null)))return invalid();
 try{reason(v.reason)}catch{return invalid()}
 return v as StoreSupportGrant;
}
export function storeSupportOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  listStoreSupportAccess:(s:Session,store:number,beforeRequest?:number,beforeGrant?:number)=>bounded(async signal=>{
   id(store);if(beforeRequest!==undefined)id(beforeRequest);if(beforeGrant!==undefined)id(beforeGrant);
   const r=await api.GET('/stores/{id}/support-access',{signal,headers:writeHeaders(s),params:{path:{id:store},query:{beforeRequest,beforeGrant}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=r.data;
   if(!record(p)||Object.keys(p).length!==4||!Array.isArray(p.requests)||p.requests.length>100||
    !Array.isArray(p.grants)||p.grants.length>100||
    (p.nextRequestId!==null&&!storeId(p.nextRequestId))||(p.nextGrantId!==null&&!storeId(p.nextGrantId)))return invalid();
   for(const c of p.requests)if(!record(c)||Object.keys(c).length!==5||!storeId(c.requestId)||!storeId(c.caseId)||!storeId(c.orderId)||!storeId(c.supportPersonId)||!isTimestamp(c.requestedAt))return invalid();
   p.grants.forEach(grant);return p;
  }),
  grantStoreSupportAccess:(s:Session,store:number,b:GrantStoreSupportInput)=>bounded(async signal=>{
   id(store);id(b.caseId);id(b.supportPersonId);key(b.requestId);reason(b.reason);
   if(!Number.isSafeInteger(b.ttlSeconds)||b.ttlSeconds<60||b.ttlSeconds>14400)throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/support-access',{signal,headers:writeHeaders(s),params:{path:{id:store}},body:b});
   if(!r.response.ok)throw new StoreSupportRequestError(r.response.status,r.response.headers?.get('X-Store-Support-Request-Fenced')==='true');
   const g=grant(r.data);
   if(g.caseId!==b.caseId||g.supportPersonId!==b.supportPersonId||g.ttlSeconds!==b.ttlSeconds||g.reason!==b.reason)return invalid();
   return g;
  }),
  revokeStoreSupportAccess:(s:Session,store:number,grantId:number,b:RevokeStoreSupportInput)=>bounded(async signal=>{
   id(store);id(grantId);id(b.expectedRevision);key(b.requestId);reason(b.reason);
   const r=await api.POST('/stores/{id}/support-access/{grantId}/revoke',{signal,headers:writeHeaders(s),params:{path:{id:store,grantId}},body:b});
   if(!r.response.ok)throw new StoreSupportRequestError(r.response.status,r.response.headers?.get('X-Store-Support-Request-Fenced')==='true');
   const g=grant(r.data);if(g.id!==grantId||g.state!=='revoked')return invalid();return g;
  }),
  readStoreSupportAccess:(s:Session,caseId:number)=>bounded(async signal=>{
   id(caseId);
   const r=await api.GET('/operator/support/cases/{id}/store-access',{signal,headers:writeHeaders(s),params:{path:{id:caseId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=r.data;
   if(!record(p)||Object.keys(p).length!==6||p.caseId!==caseId||!storeId(p.orderId)||!storeId(p.storeId)||
    typeof p.status!=='string'||!p.status||!isTimestamp(p.expiresAt)||!Array.isArray(p.items))return invalid();
   for(const v of p.items){
    if(!record(v)||Object.keys(v).length!==4||!storeId(v.id)||!storeId(v.quantity))return invalid();
    try{trimmedText(v.name,120,503);trimmedText(v.unit,40,503)}catch{return invalid()}
   }
   return p;
  }),
 };
}
