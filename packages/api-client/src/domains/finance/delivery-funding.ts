import type {ClientContext} from '../../client-context';
import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

type Schemas=components['schemas'];
export type DeliveryFundingVersion=Schemas['DeliveryFundingVersion'];
export type DeliveryFundingState=Schemas['DeliveryFundingState'];
export type ProposeDeliveryFundingInput=Schemas['ProposeDeliveryFundingInput'];
const uuid=(v:unknown):v is string=>isNonNilUuid(v)&&v===v.toLowerCase();
const currency=(v:unknown):v is string=>typeof v==='string'&&/^[A-Z]{3}$/.test(v);
const sponsor=(v:unknown):v is DeliveryFundingVersion['sponsor']=>v==='platform'||v==='store';
const nullableUuid=(v:unknown)=>v===null||uuid(v);
const invalid=():never=>{throw new ServiceError(503)};
function state(value:unknown,id:number,curr:string):DeliveryFundingState{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==4||value.storeId!==id||value.currency!==curr||
  !nullableUuid(value.currentVersion)||!Array.isArray(value.versions)||value.versions.length>50)return invalid();
 const seen=new Set<string>();
 for(const v of value.versions){
  if(!record(v)||Array.isArray(v)||Object.keys(v).length!==6||!uuid(v.versionId)||seen.has(v.versionId)||
   !nullableUuid(v.previousVersion)||v.previousVersion===v.versionId||!sponsor(v.sponsor)||
   v.scope!=='synthetic_threshold_exemption'||typeof v.consented!=='boolean'||typeof v.activated!=='boolean'||
   (v.activated&&!v.consented)||(v.versionId===value.currentVersion&&!v.activated))return invalid();
  seen.add(v.versionId);
 }
 return value as DeliveryFundingState;
}
function receipt(value:unknown,field:'versionId'|'evidenceRef',expected?:string){
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==1||!uuid(value[field])||
  (expected!==undefined&&value[field]!==expected))return invalid();
 return value[field];
}
export function deliveryFundingOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  operatorDeliveryFunding:(session:Session,id:number,curr:string)=>bounded(async signal=>{
   if(!storeId(id)||!currency(curr))throw new ServiceError(400);
   const r=await api.GET('/operator/stores/{id}/delivery-funding',{signal,headers:headers(session),params:{path:{id},query:{currency:curr}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return state(r.data,id,curr);
  }),
  storeDeliveryFunding:(session:Session,id:number,curr:string)=>bounded(async signal=>{
   if(!storeId(id)||!currency(curr))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/delivery-funding',{signal,headers:headers(session),params:{path:{id},query:{currency:curr}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return state(r.data,id,curr);
  }),
  proposeDeliveryFunding:(session:Session,id:number,input:ProposeDeliveryFundingInput)=>bounded(async signal=>{
   if(!storeId(id)||!record(input)||Object.keys(input).length!==4||!uuid(input.requestId)||!currency(input.currency)||
    !nullableUuid(input.previousVersionId)||!sponsor(input.sponsor))throw new ServiceError(400);
   const r=await api.POST('/operator/stores/{id}/delivery-funding',{signal,headers:writeHeaders(session),params:{path:{id}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return {versionId:receipt(r.data,'versionId',input.requestId)};
  }),
  consentStoreDeliveryFunding:(session:Session,id:number,versionId:string)=>bounded(async signal=>{
   if(!storeId(id)||!uuid(versionId))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/delivery-funding/{versionId}/consent',{signal,headers:writeHeaders(session),params:{path:{id,versionId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return {evidenceRef:receipt(r.data,'evidenceRef')};
  }),
  activateDeliveryFunding:(session:Session,versionId:string,input:Schemas['ActivateDeliveryFundingInput'])=>bounded(async signal=>{
   if(!uuid(versionId)||!record(input)||Object.keys(input).length!==1||!uuid(input.requestId))throw new ServiceError(400);
   const r=await api.POST('/operator/delivery-funding/{versionId}/activate',{signal,headers:writeHeaders(session),params:{path:{versionId}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return {evidenceRef:receipt(r.data,'evidenceRef')};
  }),
 };
}
