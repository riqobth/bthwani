import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId} from '../../validation/primitives';

type Schemas=components['schemas'];
export type StorePreparationEstimate=Schemas['StorePreparationEstimate'];
export type OrderStorePreparationEstimate=Schemas['OrderStorePreparationEstimate'];
export type SaveStorePreparationEstimateInput=Schemas['SaveStorePreparationEstimateInput'];
const invalid=():never=>{throw new ServiceError(503)};
const revision=(v:unknown)=>typeof v==='string'&&/^(0|[1-9][0-9]*)$/.test(v)&&Number.isSafeInteger(Number(v));
const minutes=(v:unknown)=>v===null||typeof v==='number'&&Number.isInteger(v)&&v>=1&&v<=2147483647;
export function validSaveStorePreparationEstimate(v:unknown):v is SaveStorePreparationEstimateInput{
 return record(v)&&Object.keys(v).length===3&&isNonNilUuid(v.requestId)&&v.requestId===String(v.requestId).toLowerCase()&&
  revision(v.revision)&&Number(v.revision)<Number.MAX_SAFE_INTEGER&&minutes(v.minutes);
}
function estimate(v:unknown,id:number,order=false){
 if(!record(v)||Object.keys(v).length!==3||v[order?'orderId':'storeId']!==id||!revision(v.revision)||
  !minutes(v.minutes)||(v.revision==='0'&&v.minutes!==null))return invalid();
 return v;
}
export function preparationEstimateOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  storePreparationEstimate:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/preparation-estimate',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return estimate(r.data,id) as StorePreparationEstimate;
  }),
  setStorePreparationEstimate:(s:Session,id:number,b:SaveStorePreparationEstimateInput)=>bounded(async signal=>{
   if(!storeId(id)||!validSaveStorePreparationEstimate(b))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/preparation-estimate',{signal,headers:writeHeaders(s),params:{path:{id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=estimate(r.data,id) as StorePreparationEstimate;
   if(Number(result.revision)!==Number(b.revision)+1||result.minutes!==b.minutes)return invalid();
   return result;
  }),
  publicStorePreparationEstimate:(id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/preparation-estimate/public',{signal,params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return estimate(r.data,id) as StorePreparationEstimate;
  }),
  orderStorePreparationEstimate:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/orders/{id}/preparation/estimate',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(r.response.status===204)return null;
   return estimate(r.data,id,true) as OrderStorePreparationEstimate;
  }),
 };
}
