import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId} from '../../validation/primitives';

type Schemas=components['schemas'];
export type StoreBusinessContact=Schemas['StoreBusinessContact'];
export type PublicStoreBusinessContact=Schemas['PublicStoreBusinessContact'];
export type SaveStoreBusinessContactInput=Schemas['SaveStoreBusinessContactInput'];

const invalid=():never=>{throw new ServiceError(503)};
const number=(v:unknown)=>v===null || typeof v==='string'&&/^\+[1-9][0-9]{7,14}$/.test(v);
const revision=(v:unknown)=>typeof v==='string'&&/^(0|[1-9][0-9]*)$/.test(v)&&Number.isSafeInteger(Number(v));
export function validSaveStoreBusinessContact(v:unknown):v is SaveStoreBusinessContactInput {
 return record(v)&&Object.keys(v).length===5&&isNonNilUuid(v.requestId)&&v.requestId===String(v.requestId).toLowerCase()&&
  revision(v.revision)&&Number(v.revision)<Number.MAX_SAFE_INTEGER&&typeof v.contactOnly==='boolean'&&number(v.phone)&&number(v.whatsapp);
}
function publicContact(v:unknown):PublicStoreBusinessContact {
 if(!record(v)||Object.keys(v).length!==3||typeof v.contactOnly!=='boolean'||!number(v.phone)||!number(v.whatsapp))return invalid();
 return v as PublicStoreBusinessContact;
}
function contact(v:unknown,id:number):StoreBusinessContact {
 if(!record(v)||Object.keys(v).length!==5||v.storeId!==id||!revision(v.revision)||
  typeof v.contactOnly!=='boolean'||!number(v.phone)||!number(v.whatsapp))return invalid();
 return v as StoreBusinessContact;
}
export function businessContactOperations({api,headers,writeHeaders,bounded}:ClientContext) {
 return {
  storeBusinessContact:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/business-contact',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return contact(r.data,id);
  }),
  setStoreBusinessContact:(s:Session,id:number,b:SaveStoreBusinessContactInput)=>bounded(async signal=>{
   if(!storeId(id)||!validSaveStoreBusinessContact(b))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/business-contact',{signal,headers:writeHeaders(s),params:{path:{id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=contact(r.data,id);
   if(Number(result.revision)!==Number(b.revision)+1||result.contactOnly!==b.contactOnly||
    result.phone!==b.phone||result.whatsapp!==b.whatsapp)return invalid();
   return result;
  }),
  publicStoreBusinessContact:(id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/business-contact/public',{signal,params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return publicContact(r.data);
  }),
 };
}
