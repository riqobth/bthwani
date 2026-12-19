import type {ClientContext} from '../client-context';
import type {Session} from '../contracts';
import type {components} from '../generated/api.generated';
import {ServiceError} from '../service-error';
import {record,storeId} from '../validation/primitives';

export type StoreAppearance=components['schemas']['StoreAppearance'];
export type StoreAppearanceState=components['schemas']['StoreAppearanceState'];
export type StoreAppearanceChange=components['schemas']['StoreAppearanceChange'];
export function validStoreAppearance(v:unknown):v is StoreAppearance{
 if(!record(v)||Object.keys(v).length!==2||(v.template!=='classic'&&v.template!=='featured')||
  typeof v.accent!=='string'||!/^#[0-9A-F]{6}$/.test(v.accent))return false;
 const channels=[1,3,5].map(i=>Number.parseInt((v.accent as string).slice(i,i+2),16)/255)
  .map(c=>c<=0.04045?c/12.92:((c+0.055)/1.055)**2.4);
 const luminance=0.2126*channels[0]!+0.7152*channels[1]!+0.0722*channels[2]!;
 return 1.05/(luminance+0.05)>=4.5;
}
export const defaultStoreAppearance:StoreAppearance={template:'classic',accent:'#176344'};
function revision(v:unknown):v is string{return typeof v==='string'&&/^(0|[1-9][0-9]{0,18})$/.test(v)}
function state(v:unknown):StoreAppearanceState{
 if(!record(v)||!revision(v.revision)||!['draft','submitted','published'].includes(String(v.state))||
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
   const opts={signal,headers:writeHeaders(s),params:{path:{id}},body};
   const r=operator?await api.POST('/operator/stores/{id}/appearance',opts):await api.POST('/stores/{id}/appearance',opts);
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=state(r.data);
   if(BigInt(result.revision)!==BigInt(body.revision)+BigInt(1))throw new ServiceError(503);
   return result;
  }),
 };
}
