import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {record} from '../../validation/primitives';
import {validStoreAppearance,type StoreAppearance} from './store-appearance';
function validApplicationAccent(value:unknown):value is string{return validStoreAppearance({template:'classic',accent:value})}

export type AppearanceApp='customer'|'merchant'|'captain'|'operator';
export type ApplicationAppearance=components['schemas']['ApplicationAppearance'];
export type ApplicationAppearanceState=components['schemas']['ApplicationAppearanceState'];
export type StoreDefaultsState=Omit<components['schemas']['StoreDefaultsState'],'draft'|'published'>&{draft:StoreAppearance;published:StoreAppearance};
export type StoreDefaultsChange=Omit<components['schemas']['StoreDefaultsChange'],'value'>&{value?:StoreAppearance};
export type PersonalAppearance=components['schemas']['PersonalAppearance'];
export type ApplicationAppearanceChange=components['schemas']['ApplicationAppearanceChange'];
function rev(v:unknown):v is string{return typeof v==='string'&&/^(0|[1-9][0-9]{0,18})$/.test(v)}
function value(v:unknown):v is ApplicationAppearance{
 return record(v)&&Object.keys(v).every(k=>['accent','personalAllowed','font'].includes(k))&&validApplicationAccent(v.accent)&&typeof v.personalAllowed==='boolean'&&(v.font===undefined||(v.font==='readex'||v.font==='ibm-plex'||v.font==='cairo'));
}
function state(v:unknown):ApplicationAppearanceState{
 if(!record(v)||!rev(v.revision)||!value(v.draft)||!value(v.published)||
  (v.publishedRevision!==null&&!rev(v.publishedRevision))||!Array.isArray(v.history)||!v.history.every(rev))throw new ServiceError(503);
 return v as ApplicationAppearanceState;
}
function personal(v:unknown):PersonalAppearance{
 if(!record(v)||!rev(v.revision)||(v.accent!==null&&!validApplicationAccent(v.accent))||
  typeof v.allowed!=='boolean'||!validApplicationAccent(v.effectiveAccent))throw new ServiceError(503);
 return v as PersonalAppearance;
}
function storeDefaultsState(v:unknown):StoreDefaultsState{
 if(!record(v)||!rev(v.revision)||!validStoreAppearance(v.draft)||!validStoreAppearance(v.published)||
  (v.publishedRevision!==null&&!rev(v.publishedRevision))||!Array.isArray(v.history)||!v.history.every(rev))throw new ServiceError(503);
 return v as StoreDefaultsState;
}
export function applicationAppearanceOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  applicationAppearance:(app:AppearanceApp)=>bounded(async signal=>{
   const r=await api.GET('/appearance/apps/{app}',{signal,params:{path:{app}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!value(r.data))throw new ServiceError(503);return r.data;
  }),
  operatorApplicationAppearance:(s:Session,app:AppearanceApp)=>bounded(async signal=>{
   const r=await api.GET('/operator/appearance/apps/{app}',{signal,headers:headers(s),params:{path:{app}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return state(r.data);
  }),
  changeApplicationAppearance:(s:Session,app:AppearanceApp,body:ApplicationAppearanceChange)=>bounded(async signal=>{
   if(!rev(body.revision)||(body.command==='save')!==!!body.value||
    (body.value&&(!value(body.value)||(app!=='merchant'&&body.value.personalAllowed)))||
    (body.command==='restore')!==!!body.restoreRevision||(body.restoreRevision&&(!rev(body.restoreRevision)||body.restoreRevision==='0')))throw new ServiceError(400);
   const r=await api.POST('/operator/appearance/apps/{app}',{signal,headers:writeHeaders(s),params:{path:{app}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const next=state(r.data);if(BigInt(next.revision)!==BigInt(body.revision)+1n)throw new ServiceError(503);return next;
  }),
  storeDefaults:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/appearance/store-default',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);return storeDefaultsState(r.data);
  }),
  changeStoreDefaults:(s:Session,body:StoreDefaultsChange)=>bounded(async signal=>{
   if(!rev(body.revision)||(body.command==='save')!==!!body.value||
    (body.value&&!validStoreAppearance(body.value))||(body.command==='restore')!==!!body.restoreRevision||
    (body.restoreRevision&&(!rev(body.restoreRevision)||body.restoreRevision==='0')))throw new ServiceError(400);
   const r=await api.POST('/operator/appearance/store-default',{signal,headers:writeHeaders(s),body:body as components['schemas']['StoreDefaultsChange']});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const next=storeDefaultsState(r.data);if(BigInt(next.revision)!==BigInt(body.revision)+1n)throw new ServiceError(503);return next;
  }),
  personalAppearance:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/merchant/appearance',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);return personal(r.data);
  }),
  changePersonalAppearance:(s:Session,revision:string,accent:string|null)=>bounded(async signal=>{
   if(!rev(revision)||(accent!==null&&!validApplicationAccent(accent)))throw new ServiceError(400);
   const r=await api.POST('/merchant/appearance',{signal,headers:writeHeaders(s),body:{revision,accent}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const next=personal(r.data);if(BigInt(next.revision)!==BigInt(revision)+1n)throw new ServiceError(503);return next;
  }),
 };
}
