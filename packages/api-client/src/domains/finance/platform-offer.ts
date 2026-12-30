import type {ClientContext} from '../../client-context';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

type Schemas=components['schemas'];
export type PlatformOfferInput=Schemas['PlatformOfferInput'];
export type PlatformOfferState=Schemas['PlatformOfferState'];
export type PlatformOfferVersion=Schemas['PlatformOfferVersion'];
const uuid=(v:unknown):v is string=>isNonNilUuid(v)&&v===v.toLowerCase();
const minor=(v:unknown,min=0):v is number=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=min;
const date=(v:unknown):v is string=>typeof v==='string'&&Number.isFinite(Date.parse(v));
const invalid=():never=>{throw new ServiceError(503)};
function parseState(value:unknown,id:number):PlatformOfferState {
 if(!record(value)||Object.keys(value).length!==2||value.storeId!==id||!Array.isArray(value.versions)||value.versions.length>50)return invalid();
 const seen=new Set<string>();
 for(const v of value.versions){
  if(!record(v)||Object.keys(v).length!==12||!uuid(v.versionId)||seen.has(v.versionId)||
   typeof v.code!=='string'||!/^[A-Z0-9_-]{3,32}$/.test(v.code)||typeof v.title!=='string'||!v.title.trim()||v.title.length>80||
   (v.discountType!=='fixed_minor'&&v.discountType!=='percent_bps')||!minor(v.discountValue,1)||
   (v.discountType==='percent_bps'&&v.discountValue>10000)||typeof v.currency!=='string'||!/^[A-Z]{3}$/.test(v.currency)||
   !minor(v.minSubtotalMinor)||!minor(v.budgetMinor,1)||!minor(v.spentMinor)||v.spentMinor>v.budgetMinor||
   !date(v.startsAt)||!date(v.endsAt)||Date.parse(v.endsAt)<=Date.parse(v.startsAt)||
   !['proposed','consented','active','revoked','owner_changed'].includes(String(v.state)))return invalid();
  seen.add(v.versionId);
 }
 return value as PlatformOfferState;
}
function receipt(value:unknown,expected:string){
 if(!record(value)||Object.keys(value).length!==1||!uuid(value.versionId)||value.versionId!==expected)return invalid();
 return {versionId:value.versionId};
}
export function platformOfferOperations({api,headers,writeHeaders,bounded}:ClientContext){
 const read=(session:Session,id:number,operator:boolean)=>bounded(async signal=>{
  if(!storeId(id))throw new ServiceError(400);
  const options={signal,headers:headers(session),params:{path:{id}}};
  const r=operator?await api.GET('/operator/stores/{id}/platform-offers',options):await api.GET('/stores/{id}/platform-offers',options);
  if(!r.response.ok)throw new ServiceError(r.response.status);
  return parseState(r.data,id);
 });
 return {
  operatorPlatformOffers:(s:Session,id:number)=>read(s,id,true),
  storePlatformOffers:(s:Session,id:number)=>read(s,id,false),
  proposePlatformOffer:(s:Session,id:number,input:PlatformOfferInput)=>bounded(async signal=>{
   if(!storeId(id)||!record(input)||!uuid(input.requestId)||!/^[A-Z0-9_-]{3,32}$/.test(input.code)||
    !input.title.trim()||input.title.trim()!==input.title||input.title.length>80||!['fixed_minor','percent_bps'].includes(input.discountType)||
    !minor(input.discountValue,1)||(input.discountType==='percent_bps'&&input.discountValue>10000)||
    !/^[A-Z]{3}$/.test(input.currency)||!minor(input.minSubtotalMinor)||!minor(input.budgetMinor,1)||
    !date(input.startsAt)||!date(input.endsAt)||Date.parse(input.endsAt)<=Date.parse(input.startsAt))throw new ServiceError(400);
   const r=await api.POST('/operator/stores/{id}/platform-offers',{signal,headers:writeHeaders(s),params:{path:{id}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return receipt(r.data,input.requestId);
  }),
  consentPlatformOffer:(s:Session,id:number,versionId:string)=>bounded(async signal=>{
   if(!storeId(id)||!uuid(versionId))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/platform-offers/{versionId}/consent',{signal,headers:writeHeaders(s),params:{path:{id,versionId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return receipt(r.data,versionId);
  }),
  actPlatformOffer:(s:Session,versionId:string,input:Schemas['PlatformOfferAction'])=>bounded(async signal=>{
   if(!uuid(versionId)||!uuid(input.requestId)||typeof input.enable!=='boolean')throw new ServiceError(400);
   const r=await api.POST('/operator/platform-offers/{versionId}/action',{signal,headers:writeHeaders(s),params:{path:{versionId}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return receipt(r.data,versionId);
  }),
 };
}
