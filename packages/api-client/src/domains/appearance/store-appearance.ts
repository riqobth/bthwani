import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {record,storeId} from '../../validation/primitives';

import {validStoreAppearance,type StoreAppearance} from './store-appearance-value';
export {validStoreAppearance,type StoreAppearance} from './store-appearance-value';
export type StoreAppearanceState=Omit<components['schemas']['StoreAppearanceState'],'draft'>&{draft:StoreAppearance};
export type StoreAppearanceChange=Omit<components['schemas']['StoreAppearanceChange'],'value'>&{value?:StoreAppearance};
export const defaultStoreAppearance:StoreAppearance={template:'classic',accent:'#123B65'};
function revision(v:unknown):v is string{return typeof v==='string'&&/^(0|[1-9][0-9]{0,18})$/.test(v)}
function state(v:unknown):StoreAppearanceState{
 if(!record(v)||!revision(v.revision)||typeof v.state!=='string'||!['draft','submitted','published'].includes(v.state)||
  !validStoreAppearance(v.draft)||(v.publishedRevision!==null&&!revision(v.publishedRevision))||
  !Array.isArray(v.history)||!v.history.every(revision))throw new ServiceError(503);
 return v as StoreAppearanceState;
}
export function storeAppearanceOperations({api,headers,writeHeaders,bounded}:ClientContext){
 const check=(id:number)=>{if(!storeId(id))throw new ServiceError(400)};
 return {
  publicStoreAppearance:(id:number)=>bounded(async(signal)=>{
   check(id);const r=await api.GET('/stores/{id}/appearance/public',{signal,params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!validStoreAppearance(r.data))throw new ServiceError(503);return r.data;
  }),
  storeAppearance:(s:Session,id:number,operator=false)=>bounded(async(signal)=>{
   check(id);const opts={signal,headers:headers(s),params:{path:{id}}};
   const r=operator?await api.GET('/operator/stores/{id}/appearance',opts):await api.GET('/stores/{id}/appearance',opts);
   if(!r.response.ok)throw new ServiceError(r.response.status);return state(r.data);
  }),
  changeStoreAppearance:(s:Session,id:number,body:StoreAppearanceChange,operator=false)=>bounded(async(signal)=>{
   check(id);if(!revision(body.revision)||(body.command==='save')!==!!body.value||
    (body.value&&!validStoreAppearance(body.value))||(body.command==='restore')!==!!body.restoreRevision||
    (body.restoreRevision&&(!revision(body.restoreRevision)||body.restoreRevision==='0')))throw new ServiceError(400);
   const opts={signal,headers:writeHeaders(s),params:{path:{id}},body:body as components['schemas']['StoreAppearanceChange']};
   const r=operator?await api.POST('/operator/stores/{id}/appearance',opts):await api.POST('/stores/{id}/appearance',opts);
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=state(r.data);
   if(BigInt(result.revision)!==BigInt(body.revision)+BigInt(1))throw new ServiceError(503);
   return result;
  }),
 };
}
