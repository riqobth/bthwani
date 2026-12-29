import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId,trimmedText} from '../../validation/primitives';
import {parseCatalogOfferIdentity,type CatalogOfferIdentity} from './offer-identity';

export type PreparationNote={text:string;identityVersion:string};
export type OfferPreparationNote={storeId:number;itemId:number;identityVersion:string;revision:number;enabled:boolean;stale:boolean;identity:CatalogOfferIdentity};
export type OfferPreparationNoteReceipt=Omit<OfferPreparationNote,'identity'>;
export type SaveOfferPreparationNoteInput={requestId:string;expectedRevision:number;identityVersion:string;enabled:boolean};

export function validPreparationNoteText(value:unknown):value is string {
 try {trimmedText(value,300,400);return true} catch {return false}
}
export function validPreparationIdentityVersion(value:unknown):value is string {
 return typeof value==='string'&&/^[a-f0-9]{64}$/.test(value);
}
export function validSaveOfferPreparationNoteInput(value:unknown):value is SaveOfferPreparationNoteInput {
 return record(value)&&!Array.isArray(value)&&Object.keys(value).length===4&&
  isNonNilUuid(value.requestId)&&value.requestId===value.requestId.toLowerCase()&&
  typeof value.expectedRevision==='number'&&Number.isSafeInteger(value.expectedRevision)&&value.expectedRevision>=0&&
  value.expectedRevision<Number.MAX_SAFE_INTEGER&&validPreparationIdentityVersion(value.identityVersion)&&typeof value.enabled==='boolean';
}
function receipt(value:unknown,store:number,item:number):OfferPreparationNoteReceipt {
 if(!record(value)||Array.isArray(value)||value.storeId!==store||value.itemId!==item||
  !validPreparationIdentityVersion(value.identityVersion)||typeof value.revision!=='number'||!Number.isSafeInteger(value.revision)||
  value.revision<0||typeof value.enabled!=='boolean'||typeof value.stale!=='boolean'||
  (value.revision===0&&(value.enabled||value.stale))||(value.stale&&value.enabled))throw new ServiceError(503);
 return {storeId:store,itemId:item,identityVersion:value.identityVersion,revision:value.revision,enabled:value.enabled,stale:value.stale};
}
export function offerPreparationNoteOperations({api,contexts,headers,bounded}:ClientContext) {
 const validIds=(store:number,item:number)=>storeId(store)&&storeId(item);
 return {
  ownerOfferPreparationNote:(s:Session,store:number,item:number)=>bounded(async signal=>{
   if(!contexts.has(s)||!validIds(store,item))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items/{itemId}/preparation-note',{signal,cache:'no-store',headers:headers(s),params:{path:{id:store,itemId:item}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==7)throw new ServiceError(503);
   return {...receipt(v,store,item),identity:parseCatalogOfferIdentity(v.identity)};
  }),
  saveOfferPreparationNote:(s:Session,store:number,item:number,input:SaveOfferPreparationNoteInput)=>bounded(async signal=>{
   if(!contexts.has(s)||!validIds(store,item)||!validSaveOfferPreparationNoteInput(input))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/items/{itemId}/preparation-note',{signal,headers:headers(s),params:{path:{id:store,itemId:item}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data)||Object.keys(r.data).length!==6)throw new ServiceError(503);
   const result=receipt(r.data,store,item);
   if(result.revision!==input.expectedRevision+1||result.identityVersion!==input.identityVersion||
    result.enabled!==input.enabled||result.stale)throw new ServiceError(503);
   return result;
  })
 };
}
